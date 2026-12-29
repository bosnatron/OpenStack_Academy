package Academy::Verification;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id);
use Academy::Password qw(hash_password validate_new_password);
use Crypt::URandom qw(urandom);
use Digest::SHA qw(sha256_hex);
use Academy::EmailAddress qw(valid_email);

# Internal workflow only. A future verified delivery adapter and HTTP boundary
# must be separately reviewed; this module does not authenticate a session or
# grant any Academy role. Never expose the issue result in an HTTP response.
sub _issue_in_transaction {
        my ($dbh,$account,$purpose,$expires)=@_;
        my $row=$dbh->selectrow_hashref(q{SELECT a.active,a.identity_verified,i.enabled,i.password_hash,i.contact_email
          FROM academy_accounts a JOIN academy_local_identities i ON i.account_id=a.id WHERE a.id=?},undef,$account);
        croak 'challenge unavailable' unless $row && $row->{active} && $row->{enabled};
        croak 'challenge unavailable' if $purpose eq 'create_password' && ($row->{identity_verified} || defined($row->{password_hash}));
        croak 'challenge unavailable' if $purpose eq 'reset_password' && (!$row->{identity_verified} || !defined($row->{password_hash}));
        my ($future)=$dbh->selectrow_array(q{SELECT ? > CAST(strftime('%s','now') AS INTEGER)},undef,$expires);
        croak 'challenge unavailable' unless $future;
        my $bytes=urandom(32); croak 'random source unavailable' unless defined($bytes) && length($bytes)==32;
        my $token=unpack('H*',$bytes);
        $dbh->do(q{UPDATE academy_verification_challenges SET state='revoked' WHERE account_id=? AND purpose=? AND state='open'},undef,$account,$purpose);
        $dbh->do(q{INSERT INTO academy_verification_challenges(account_id,purpose,token_digest,delivery_email,expires_at) VALUES(?,?,?,?,?)},undef,$account,$purpose,sha256_hex($token),$row->{contact_email},$expires);
        return $token;
}
sub issue {
    my ($self,%args)=@_;
    my $account=valid_id($args{account_id}); my $expires=valid_id($args{expires_at});
    my $purpose=$args{purpose};
    croak 'challenge unavailable' unless defined($purpose) && !ref($purpose) && $purpose =~ /\A(?:create_password|reset_password)\z/;
    return $self->_transaction(sub {
        return _issue_in_transaction($self->{dbh},$account,$purpose,$expires);
    });
}
sub _validate_registration {
    my ($username,$email)=@_;
    croak 'invalid registration' unless defined($username) && !ref($username)
      && length($username)>=1 && length($username)<=100 && $username =~ /\S/
      && $username !~ /[\x00-\x20\x7f]/;
    croak 'invalid registration' unless valid_email($email);
}
sub validate_registration {
    my ($class,%args)=@_;
    _validate_registration($args{username},$args{contact_email});
    return 1;
}
sub register_learner {
    my ($self,%args)=@_;
    my $username=$args{username}; my $email=$args{contact_email};
    my $expires=valid_id($args{expires_at});
    _validate_registration($username,$email);
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};
        $dbh->do('INSERT INTO academy_accounts DEFAULT VALUES');
        my $id=$dbh->sqlite_last_insert_rowid;
        $dbh->do('INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(?,?,?,NULL)',undef,$id,$username,$email);
        $dbh->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(?,'learner','active')},undef,$id);
        $dbh->do('INSERT INTO academy_learners(id) VALUES(?)',undef,$id);
        my $token=_issue_in_transaction($dbh,$id,'create_password',$expires);
        return {account_id=>$id,delivery_email=>$email,verification_token=>$token};
    });
}
sub register_or_reissue {
    my ($self,%args)=@_;
    my $username=$args{username};my $email=$args{contact_email};
    my $expires=valid_id($args{expires_at});_validate_registration($username,$email);
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};
        my $match=$dbh->selectrow_hashref(q{SELECT i.account_id,i.contact_email,i.enabled,i.password_hash,a.active,a.identity_verified
          FROM academy_local_identities i JOIN academy_accounts a ON a.id=i.account_id WHERE i.username=? AND i.contact_email=?},undef,$username,$email);
        if ($match) {
            return unless $match->{active} && $match->{enabled} && !$match->{identity_verified} && !defined($match->{password_hash});
            my $token=_issue_in_transaction($dbh,$match->{account_id},'create_password',$expires);
            return {account_id=>$match->{account_id},delivery_email=>$match->{contact_email},verification_token=>$token};
        }
        my ($conflict)=$dbh->selectrow_array('SELECT 1 FROM academy_local_identities WHERE username=? OR contact_email=? LIMIT 1',undef,$username,$email);
        return if $conflict;
        return $self->register_learner(username=>$username,contact_email=>$email,expires_at=>$expires);
    });
}
sub issue_reset_for_contact {
    my ($self,%args)=@_;
    my $email=$args{contact_email};my $expires=valid_id($args{expires_at});
    croak 'invalid recovery' unless valid_email($email);
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};
        my $row=$dbh->selectrow_hashref(q{SELECT i.account_id,i.contact_email,i.enabled,i.password_hash,a.active,a.identity_verified
          FROM academy_local_identities i JOIN academy_accounts a ON a.id=i.account_id WHERE i.contact_email=?},undef,$email);
        return unless $row && $row->{active} && $row->{enabled} && $row->{identity_verified} && defined($row->{password_hash});
        my $token=_issue_in_transaction($dbh,$row->{account_id},'reset_password',$expires);
        return {account_id=>$row->{account_id},delivery_email=>$row->{contact_email},verification_token=>$token};
    });
}
sub consume_and_set_password {
    my ($self,%args)=@_;
    my $token=$args{token};
    croak 'challenge unavailable' unless defined($token) && !ref($token) && $token =~ /\A[0-9a-f]{64}\z/;
    validate_new_password($args{new_password});
    my $hash=hash_password($args{new_password});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};
        my $row=$dbh->selectrow_hashref(q{SELECT c.id,c.account_id,c.purpose,c.delivery_email,a.active,a.identity_verified,i.enabled,i.password_hash,i.contact_email
          FROM academy_verification_challenges c JOIN academy_accounts a ON a.id=c.account_id
          JOIN academy_local_identities i ON i.account_id=a.id
          WHERE c.token_digest=? AND c.state='open' AND c.expires_at > CAST(strftime('%s','now') AS INTEGER)},undef,sha256_hex($token));
        croak 'challenge unavailable' unless $row && $row->{active} && $row->{enabled};
        croak 'challenge unavailable' unless $row->{delivery_email} eq $row->{contact_email};
        croak 'challenge unavailable' if $row->{purpose} eq 'create_password' && ($row->{identity_verified} || defined($row->{password_hash}));
        croak 'challenge unavailable' if $row->{purpose} eq 'reset_password' && (!$row->{identity_verified} || !defined($row->{password_hash}));
        my $changed=$dbh->do(q{UPDATE academy_verification_challenges SET state='used',consumed_at=CAST(strftime('%s','now') AS INTEGER) WHERE id=? AND state='open'},undef,$row->{id});
        croak 'challenge unavailable' unless $changed==1;
        $dbh->do('UPDATE academy_local_identities SET password_hash=? WHERE account_id=?',undef,$hash,$row->{account_id});
        $dbh->do('UPDATE academy_accounts SET identity_verified=1 WHERE id=?',undef,$row->{account_id}) if $row->{purpose} eq 'create_password';
        return 1;
    });
}
1;
