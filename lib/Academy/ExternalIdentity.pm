package Academy::ExternalIdentity;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Scalar::Util qw(blessed);
use URI;

# The identity object MUST be the result of OIDC::Client's verified login,
# never constructed from request parameters. No email-based account linking.
sub new {
    my ($class,%args)=@_;
    my $self=$class->SUPER::new(%args);
    my $issuer=$args{issuer};
    croak 'trusted issuer required' unless defined($issuer) && !ref($issuer) && length($issuer)<=1024;
    my $uri=URI->new($issuer);
    croak 'invalid issuer' unless lc($uri->scheme // '') eq 'https' && $uri->can('host') && defined($uri->host) && length($uri->host)
      && !defined($uri->userinfo) && !defined($uri->query) && !defined($uri->fragment);
    croak 'invalid clock' if exists($args{clock}) && ref($args{clock}) ne 'CODE';
    $self->{issuer}=$issuer;$self->{clock}=$args{clock} || sub {time};
    return $self;
}
sub authenticate {
    my ($self,%args)=@_;
    my $identity=$args{identity};
    croak 'identity unavailable' unless blessed($identity) && $identity->isa('OIDC::Client::Identity');
    my $claims=$identity->claims;my $subject=$identity->subject;
    my $now=$self->{clock}->();
    croak 'invalid clock' unless defined($now) && !ref($now) && $now =~ /\A[1-9][0-9]{0,11}\z/;
    croak 'identity unavailable' unless ref($claims) eq 'HASH' && defined($claims->{iss}) && !ref($claims->{iss}) && $claims->{iss} eq $self->{issuer}
      && defined($subject) && !ref($subject) && length($subject)>0 && length($subject)<=255
      && defined($claims->{sub}) && !ref($claims->{sub}) && $claims->{sub} eq $subject
      && defined($claims->{exp}) && !ref($claims->{exp}) && $claims->{exp} =~ /\A[1-9][0-9]{0,11}\z/ && $claims->{exp}>$now
      && defined($identity->expires_at) && $identity->expires_at>$now;
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};
        my $account=$dbh->selectrow_hashref(q{SELECT a.id,a.active,a.identity_verified,a.auth_generation
          FROM academy_external_identities e JOIN academy_accounts a ON a.id=e.account_id WHERE e.issuer=? AND e.subject=?},undef,$self->{issuer},$subject);
        if (!$account) {
            $dbh->do('INSERT INTO academy_accounts(identity_verified) VALUES(1)');
            my $id=$dbh->sqlite_last_insert_rowid;
            $dbh->do('INSERT INTO academy_external_identities(issuer,subject,account_id) VALUES(?,?,?)',undef,$self->{issuer},$subject,$id);
            $dbh->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(?,'learner','active')},undef,$id);
            $dbh->do('INSERT INTO academy_learners(id) VALUES(?)',undef,$id);
            $account={id=>$id,active=>1,identity_verified=>1,auth_generation=>0};
        }
        croak 'identity unavailable' unless $account->{active} && $account->{identity_verified};
        return {account_id=>$account->{id},generation=>$account->{auth_generation},issued_at=>0+$now,last_seen=>0+$now};
    });
}
1;
