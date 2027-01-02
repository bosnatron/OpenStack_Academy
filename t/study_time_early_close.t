use strict;use warnings;use Test::More;use File::Temp qw(tempdir);use DBI;
use Academy::StudyTime;
my $dir=tempdir(CLEANUP=>1);my $path="$dir/fixture.sqlite";
{local $ENV{ACADEMY_DB}=$path;do './t/fixtures/curriculum_revision_seed.pl' or die $@ || $!}
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
my $now=int(time);no warnings 'redefine';local *Academy::StudyTime::_now=sub {$now};
my $clock=Academy::StudyTime->new(dbh=>$db);
my $activity=sub {my ($token,$seq,$action,$event)=@_;return $clock->activity(learner_id=>2,lesson_id=>1,tab_token=>$token,sequence=>$seq,action=>$action,event_at=>$event)};
my $first='e'x32;
my $close_first=eval {$activity->($first,2,'close',0);1};ok($close_first,'close received before the pending open is retained');
my $late_open=eval {$activity->($first,1,'open',0);1};ok($late_open,'late open is harmless');
my ($closed)=$db->selectrow_array('SELECT closed FROM academy_study_activity_tabs WHERE learner_id=2 AND tab_token=?',undef,$first);
is($closed,1,'late open cannot reopen an already closed page');
my $second='f'x32;$activity->($second,1,'open',0);$now+=7;
my $close_second=eval {$activity->($second,2,'close',0);1};ok($close_second,'early close after open is accepted without a client timestamp');
my $total=$clock->start(learner_id=>2,lesson_id=>1)->{total_seconds};is($total,0,'unanchored close never credits an uncertain interval');
ok(!eval {$activity->($second,3,'heartbeat',0);1},'heartbeat cannot use the unanchored close marker');
ok(!eval {$activity->('c'x32,2,'close',$now);1},'unknown timestamped close remains rejected');
$db->disconnect;done_testing;
