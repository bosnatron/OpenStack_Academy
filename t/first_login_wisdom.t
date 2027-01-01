use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::FirstLogin;
use Config;
use POSIX ();
my $dir=tempdir(CLEANUP=>1);my $path="$dir/login.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $d=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do('PRAGMA foreign_keys=ON');
$d->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1),(3,1),(4,1)');
$d->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'learner','active'),(2,'learner','active'),(2,'administrator','active'),(3,'professor','active'),(4,'learner','revoked')});
sub first {Academy::FirstLogin->record(dbh=>$d,account_id=>$_[0],learner_login=>$_[1])}
is(first(1,1),1,'first learner login is eligible');
is(first(1,1),0,'second learner login is not eligible');
is(first(2,0),0,'administrator login does not show learner message');
is(first(2,1),0,'prior administrator login prevents a later first-ever message');
is(first(3,1),0,'professor without learner role does not receive message');
is(first(4,1),0,'revoked learner does not receive message');
$d->do('DELETE FROM academy_learner_first_login WHERE account_id=1');
$d->do('BEGIN IMMEDIATE');is(first(1,1),1,'transaction can reserve first login');$d->do('ROLLBACK');
is(first(1,1),1,'rolled-back login did not consume the notice');
$d->disconnect;$d=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
is(Academy::FirstLogin->record(dbh=>$d,account_id=>1,learner_login=>1),0,'repeat is suppressed after reopening database');
$d->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(5,1)');
$d->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(5,'learner','active')});
$d->disconnect;
SKIP: {
    skip 'fork unavailable', 1 unless $Config{d_fork};
    pipe(my $read,my $write) or die $!;my @pids;
    for (1..2) {
        my $pid=fork();die 'fork failed' unless defined $pid;
        if (!$pid) {
            close $read;
            my $child=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1,sqlite_busy_timeout=>5000});
            $child->do('BEGIN IMMEDIATE');my $result=Academy::FirstLogin->record(dbh=>$child,account_id=>5,learner_login=>1);$child->do('COMMIT');
            print {$write} "$result\n";close $write;$child->disconnect;POSIX::_exit(0);
        }
        push @pids,$pid;
    }
    close $write;my @results=sort map {chomp;0+$_} <$read>;close $read;waitpid($_,0) for @pids;
    is_deeply(\@results,[0,1],'concurrent logins claim the first-login message at most once');
}
done_testing;
