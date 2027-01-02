package Academy::School;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_active_role);
use Crypt::URandom qw(urandom);
use Digest::SHA qw(sha256_hex);

# Internal service only. The actor must come from an authenticated server-side
# session. No HTTP route, role grant or teacher-verification process is provided.
sub _professor {
    my ($dbh,$professor) = @_;
    require_active_role($dbh,$professor,'professor');
    my ($verified)=$dbh->selectrow_array(q{SELECT 1 FROM academy_professor_verifications WHERE professor_id=? AND status='verified'},undef,$professor);
    croak 'professor unavailable' unless $verified;
}
sub _owned_class {
    my ($dbh,$professor,$class) = @_;
    _professor($dbh,$professor);
    my $result=$dbh->selectrow_hashref('SELECT id,school,city,grade,academic_year,language,course,capacity,revision FROM academy_classes WHERE id=? AND professor_id=? AND active=1',undef,$class,$professor);
    croak 'class unavailable' unless $result;
    return $result;
}
sub _field {
    my ($value) = @_;
    croak 'invalid class field' unless defined($value) && !ref($value) && length($value) >= 1 && length($value) <= 200 && $value =~ /\S/ && $value !~ /[\x00-\x1f\x7f]/;
    return $value;
}
sub _validated_class_values {
    my ($args)=@_;
    my @fields=map { _field($args->{$_}) } qw(school city grade academic_year language course);
    croak 'invalid language' unless $fields[4] eq 'bs' || $fields[4] eq 'en';
    croak 'invalid academic year' unless $fields[3] =~ /\A([0-9]{4})\/([0-9]{4})\z/ && $2 == $1+1;
    my $capacity=valid_id($args->{capacity});
    return (\@fields,$capacity);
}
sub _update_class_values {
    my ($dbh,$class,$current,$revision,$fields,$capacity)=@_;
    croak 'class changed' unless $current->{revision}==$revision;
    my ($members)=$dbh->selectrow_array('SELECT COUNT(*) FROM academy_class_members WHERE class_id=?',undef,$class);
    croak 'capacity below enrollment' if $capacity < $members;
    my @names=qw(school city grade academic_year language course);
    my $changed=grep {$current->{$names[$_]} ne $fields->[$_]} 0..$#names;
    $changed ||= $current->{capacity}!=$capacity;
    return 0 unless $changed;
    $dbh->do(q{UPDATE academy_classes SET school=?,city=?,grade=?,academic_year=?,language=?,course=?,capacity=? WHERE id=?},undef,@$fields,$capacity,$class);
    return 1;
}
sub request_professor {
    my ($self,%args)=@_;
    my $account=valid_id($args{learner_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$account,'learner');
        my ($status)=$dbh->selectrow_array('SELECT status FROM academy_professor_verifications WHERE professor_id=?',undef,$account);
        croak 'professor request unavailable' if defined($status) && ($status eq 'pending' || $status eq 'verified');
        $dbh->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(?,'professor','pending')
          ON CONFLICT(account_id,role) DO UPDATE SET status='pending'},undef,$account);
        $dbh->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(?,'pending',NULL,NULL)
          ON CONFLICT(professor_id) DO UPDATE SET status='pending',reviewed_by=NULL,reviewed_at=NULL},undef,$account);
        return 1;
    });
}
sub create_class {
    my ($self,%args)=@_;
    my $actor=valid_id($args{professor_id});
    my @fields=map { _field($args{$_}) } qw(school city grade academic_year language course);
    croak 'invalid language' unless $fields[4] eq 'bs' || $fields[4] eq 'en';
    croak 'invalid academic year' unless $fields[3] =~ /\A([0-9]{4})\/([0-9]{4})\z/ && $2 == $1+1;
    my $capacity=valid_id($args{capacity});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; _professor($dbh,$actor);
        $dbh->do(q{INSERT INTO academy_classes(professor_id,school,city,grade,academic_year,language,course,capacity) VALUES(?,?,?,?,?,?,?,?)},undef,$actor,@fields,$capacity);
        return $dbh->sqlite_last_insert_rowid;
    });
}
sub list_classes {
    my ($self,%args)=@_;
    my $actor=valid_id($args{professor_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; _professor($dbh,$actor);
        return $dbh->selectall_arrayref(q{SELECT id,school,city,grade,academic_year,language,course,capacity,revision,
          (SELECT COUNT(*) FROM academy_class_members m WHERE m.class_id=c.id) AS member_count
          FROM academy_classes c WHERE professor_id=? AND active=1 ORDER BY id}, {Slice=>{}}, $actor);
    });
}
sub update_class {
    my ($self,%args)=@_;
    my $actor=valid_id($args{professor_id}); my $class=valid_id($args{class_id});my $revision=valid_id($args{expected_revision});
    my ($fields,$capacity)=_validated_class_values(\%args);
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};my $current=_owned_class($dbh,$actor,$class);
        _update_class_values($dbh,$class,$current,$revision,$fields,$capacity);
        return 1;
    });
}
sub issue_invitation {
    my ($self,%args)=@_;
    my $actor=valid_id($args{professor_id}); my $class=valid_id($args{class_id});
    my $expires=valid_id($args{expires_at});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; _owned_class($dbh,$actor,$class);
        my ($future)=$dbh->selectrow_array(q{SELECT ? > CAST(strftime('%s','now') AS INTEGER)},undef,$expires);
        croak 'invalid expiration' unless $future;
        my $bytes=urandom(32); croak 'random generator failed' unless defined($bytes) && length($bytes)==32;
        my $token=unpack('H*',$bytes);
        $dbh->do('INSERT INTO academy_invitations(class_id,token_digest,expires_at) VALUES(?,?,?)',undef,$class,sha256_hex($token),$expires);
        return { id=>$dbh->sqlite_last_insert_rowid, token=>$token };
    });
}
sub revoke_invitation {
    my ($self,%args)=@_;
    my $actor=valid_id($args{professor_id}); my $class=valid_id($args{class_id}); my $invitation=valid_id($args{invitation_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; _owned_class($dbh,$actor,$class);
        my $changed=$dbh->do(q{UPDATE academy_invitations SET state='revoked' WHERE id=? AND class_id=? AND state='open'},undef,$invitation,$class);
        croak 'invitation unavailable' unless $changed==1;
        return 1;
    });
}
sub list_invitations {
    my ($self,%args)=@_;
    my $actor=valid_id($args{professor_id}); my $class=valid_id($args{class_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; _owned_class($dbh,$actor,$class);
        # Never return either the bearer token or its stored digest.
        return $dbh->selectall_arrayref(q{SELECT id,state,expires_at,used_by FROM academy_invitations WHERE class_id=? ORDER BY id}, {Slice=>{}}, $class);
    });
}
sub remove_member {
    my ($self,%args)=@_;
    my $actor=valid_id($args{professor_id}); my $class=valid_id($args{class_id});
    my $learner=valid_id($args{learner_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; _owned_class($dbh,$actor,$class);
        my $changed=$dbh->do('DELETE FROM academy_class_members WHERE class_id=? AND learner_id=?',undef,$class,$learner);
        croak 'member unavailable' unless $changed==1;
        return 1;
    });
}
sub archive_class {
    my ($self,%args)=@_;
    my $actor=valid_id($args{professor_id}); my $class=valid_id($args{class_id});my $revision=valid_id($args{expected_revision});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};my $current=_owned_class($dbh,$actor,$class);
        croak 'class changed' unless $current->{revision}==$revision;
        my $changed=$dbh->do('UPDATE academy_classes SET active=0 WHERE id=? AND professor_id=? AND active=1',undef,$class,$actor);
        croak 'class unavailable' unless $changed==1;
        $dbh->do(q{UPDATE academy_invitations SET state='revoked' WHERE class_id=? AND state='open'},undef,$class);
        return 1;
    });
}
sub redeem_invitation {
    my ($self,%args)=@_;
    my $learner=valid_id($args{learner_id}); my $token=$args{token};
    croak 'invitation unavailable' unless defined($token) && !ref($token) && $token =~ /\A[0-9a-f]{64}\z/;
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; require_active_role($dbh,$learner,'learner');
        my $inv=$dbh->selectrow_hashref(q{SELECT i.id,i.class_id,c.professor_id,c.capacity FROM academy_invitations i
          JOIN academy_classes c ON c.id=i.class_id WHERE i.token_digest=? AND i.state='open' AND c.active=1
          AND i.expires_at > CAST(strftime('%s','now') AS INTEGER)},undef,sha256_hex($token)) or croak 'invitation unavailable';
        _professor($dbh,$inv->{professor_id});
        my ($already)=$dbh->selectrow_array('SELECT 1 FROM academy_class_members WHERE class_id=? AND learner_id=?',undef,$inv->{class_id},$learner);
        croak 'already a class member' if $already;
        my ($size)=$dbh->selectrow_array('SELECT COUNT(*) FROM academy_class_members WHERE class_id=?',undef,$inv->{class_id});
        croak 'class full' if $size >= $inv->{capacity};
        $dbh->do('INSERT INTO academy_class_members(class_id,learner_id) VALUES(?,?)',undef,$inv->{class_id},$learner);
        my $changed=$dbh->do(q{UPDATE academy_invitations SET state='used',used_by=? WHERE id=? AND state='open'},undef,$learner,$inv->{id});
        croak 'invitation unavailable' unless $changed==1;
        return $inv->{class_id};
    });
}
sub class_report {
    my ($self,%args)=@_;
    my $actor=valid_id($args{professor_id}); my $class=valid_id($args{class_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; my $class_info=_owned_class($dbh,$actor,$class);
        my $members=$dbh->selectall_arrayref('SELECT learner_id,joined_at FROM academy_class_members WHERE class_id=? ORDER BY learner_id',{Slice=>{}},$class);
        my $results=$dbh->selectall_arrayref(q{SELECT a.learner_id,a.lesson_id,a.id AS attempt_id,a.score,a.result,a.graded_at
          FROM assessment_attempts a JOIN academy_class_members m ON m.learner_id=a.learner_id AND m.class_id=a.class_id WHERE a.class_id=? AND a.state='graded' ORDER BY a.id},{Slice=>{}},$class);
        my $study=$dbh->selectall_arrayref(q{SELECT s.learner_id,s.lesson_id,s.started_at,s.accumulated_seconds AS total_seconds,
          (SELECT COALESCE(SUM(x.accumulated_seconds),0) FROM academy_study_time x WHERE x.learner_id=s.learner_id) AS overall_seconds
          FROM academy_study_time s JOIN academy_class_members m ON m.learner_id=s.learner_id
          WHERE m.class_id=? ORDER BY s.learner_id,s.lesson_id},{Slice=>{}},$class);
        return { class=>$class_info, members=>$members, results=>$results, study_times=>$study };
    });
}
1;
