package Academy::Storage;
use strict;
use warnings;
use Carp qw(croak);
use Exporter 'import';
use Scalar::Util qw(refaddr);
use Academy::SQLiteCompat ();
our @EXPORT_OK = qw(valid_id require_active_role require_ceo_admin learner_admitted require_learner_admitted);
my %academy_write_transactions;

sub new {
    my ($class, %args) = @_;
    my $dbh = $args{dbh} or croak 'database handle required';
    croak 'SQLite database required' unless ($dbh->{Driver}{Name} // '') eq 'SQLite';
    # All Academy content is Unicode text. Strict decoding avoids silently
    # returning UTF-8 bytes as characters or accepting malformed text.
    Academy::SQLiteCompat::configure($dbh);
    croak 'SQLite foreign keys must be enabled' unless $dbh->selectrow_array('PRAGMA foreign_keys');
    croak 'database handle must use RaiseError' unless $dbh->{RaiseError};
    croak 'database handle must use AutoCommit' unless $dbh->{AutoCommit};
    return bless { dbh => $dbh }, $class;
}
sub valid_id {
    my ($value) = @_;
    croak 'invalid identifier' unless defined($value) && !ref($value) && $value =~ /\A[1-9][0-9]*\z/ && length($value) <= 18;
    return $value;
}
sub _transaction {
    my ($self, $work) = @_;
    my $dbh = $self->{dbh};
    # Nested operations must share an existing SQLite write transaction so
    # that authority checks and protected work serialize against revocation.
    if (!$dbh->sqlite_get_autocommit) {
        Academy::SQLiteCompat::require_write_transaction($dbh, $academy_write_transactions{refaddr($dbh)});
        $dbh->do('SAVEPOINT academy_nested');
        my ($result,$error);
        eval { $result=$work->(); $dbh->do('RELEASE SAVEPOINT academy_nested'); 1 }
          or do { $error=$@ || 'transaction failed'; eval { $dbh->do('ROLLBACK TO SAVEPOINT academy_nested'); $dbh->do('RELEASE SAVEPOINT academy_nested') }; };
        die $error if $error;
        return $result;
    }
    $dbh->do('BEGIN IMMEDIATE');
    local $academy_write_transactions{refaddr($dbh)} = 1;
    my ($result, $error);
    eval { $result = $work->(); $dbh->do('COMMIT'); 1 } or do { $error = $@ || 'transaction failed'; eval { $dbh->do('ROLLBACK') }; };
    die $error if $error;
    return $result;
}
sub require_active_role {
    my ($dbh,$account,$role) = @_;
    croak 'invalid role' unless defined($role) && $role =~ /\A(?:learner|professor|administrator)\z/;
    my ($allowed) = $dbh->selectrow_array(q{SELECT 1 FROM academy_accounts a JOIN academy_account_roles r ON r.account_id=a.id WHERE a.id=? AND a.active=1 AND a.identity_verified=1 AND r.role=? AND r.status='active'}, undef, $account, $role);
    croak 'account unavailable' unless $allowed;
}
sub require_ceo_admin {
    my ($dbh,$account,$ceo)=@_;
    require_active_role($dbh,$account,'administrator');
    croak 'preview unavailable' unless defined($ceo) && !ref($ceo) && $ceo =~ /\A[1-9][0-9]{0,17}\z/ && $account eq $ceo;
    return 1;
}
sub learner_admitted {
    my ($dbh,$account)=@_;
    require_active_role($dbh,$account,'learner');
    return $dbh->selectrow_array(q{SELECT 1 WHERE EXISTS(
       SELECT 1 FROM academy_independent_admission WHERE learner_id=? AND status='approved'
      ) OR EXISTS(
       SELECT 1 FROM academy_class_members m
       JOIN academy_classes c ON c.id=m.class_id AND c.active=1
       JOIN academy_accounts a ON a.id=c.professor_id AND a.active=1 AND a.identity_verified=1
       JOIN academy_account_roles r ON r.account_id=a.id AND r.role='professor' AND r.status='active'
       JOIN academy_professor_verifications v ON v.professor_id=a.id AND v.status='verified'
       WHERE m.learner_id=? AND EXISTS(SELECT 1 FROM academy_invitations i
          WHERE i.class_id=m.class_id AND i.used_by=m.learner_id AND i.state='used')
      )},undef,$account,$account) ? 1 : 0;
}
sub require_learner_admitted {
    my ($dbh,$account)=@_;
    croak 'admission unavailable' unless learner_admitted($dbh,$account);
    return 1;
}
1;
