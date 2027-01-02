use strict;use warnings;use Test::More;use File::Temp qw(tempdir);use DBI;use POSIX qw(_exit);
use Academy::StudyTime;
plan skip_all => 'fork requires a native fork-capable Perl' if $^O eq 'MSWin32';
my $dir=tempdir(CLEANUP=>1);my $path="$dir/race.sqlite";
{local $ENV{ACADEMY_DB}=$path;do './t/fixtures/curriculum_revision_seed.pl' or die $@ || $!}
sub connect_db {my $d=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do('PRAGMA foreign_keys=ON');$d->sqlite_busy_timeout(5000);return $d}
my $db=connect_db();my $tick=int(time);no warnings 'redefine';local *Academy::StudyTime::_now=sub {$tick};
$db->do('UPDATE academy_lessons SET student_available=1 WHERE id=2');
$db->do(q{INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(3,2,1) ON CONFLICT(learner_id,lesson_id) DO UPDATE SET unlocked=1});
sub race {
 my ($learner,$lessons)=@_;my $svc=Academy::StudyTime->new(dbh=>$db);my @tokens=('a'x31 . $learner,'b'x31 . $learner);
 for my $i (0..1) {$svc->activity(learner_id=>$learner,lesson_id=>$lessons->[$i],tab_token=>$tokens[$i],sequence=>1,action=>'open')}
 undef $svc;$db->disconnect;undef $db;$tick+=10;
 pipe(my $read,my $write) or die $!;my @pids;
 for my $i (0..1) {
  my $pid=fork();die 'fork failed' unless defined $pid;
  if (!$pid) {close $write;my $byte;sysread($read,$byte,1)==1 or _exit(3);my $d=connect_db();my $s=Academy::StudyTime->new(dbh=>$d);
    my $ok=eval {$s->activity(learner_id=>$learner,lesson_id=>$lessons->[$i],tab_token=>$tokens[$i],sequence=>2,action=>'heartbeat');1};
    $d->disconnect;_exit($ok?0:4);
  }
  push @pids,$pid;
 }
 close $read;syswrite($write,'xx')==2 or die $!;close $write;my @status;
 for my $pid (@pids) {waitpid($pid,0);push @status,$?}
 $db=connect_db();return (\@status,$db->selectrow_array('SELECT COALESCE(SUM(accumulated_seconds),0) FROM academy_study_time WHERE learner_id=?',undef,$learner));
}
my ($same_status,$same)=race(2,[1,1]);is_deeply($same_status,[0,0],'simultaneous same-lesson workers both succeed');is($same,10,'same-lesson tabs credit one interval');
my ($different_status,$different)=race(3,[1,2]);is_deeply($different_status,[0,0],'simultaneous different-lesson workers both succeed');is($different,10,'different-lesson tabs credit one overall interval');
$db->disconnect;done_testing;
