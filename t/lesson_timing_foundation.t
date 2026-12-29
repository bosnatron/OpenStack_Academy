use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::Administrator;
my $dir=tempdir(CLEANUP=>1);my $path="$dir/timing.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'learner','active')});
$db->do('INSERT INTO academy_lessons(id,position,student_available,assessment_enabled) VALUES(1,1,1,0),(2,2,0,0)');
my $admin=Academy::Administrator->new(dbh=>$db,max_age=>600,idle_timeout=>120,clock=>sub{1000});
my $session=sub {{account_id=>$_[0],generation=>0,issued_at=>900,last_seen=>950}};
my %settings=(lesson_id=>1,expected_revision=>1,expected_study_wait=>0,expected_answer_wait=>0,study_wait_seconds=>12,answer_wait_seconds=>3);
sub rejected {my ($actor,$values,$name)=@_;ok(!eval {$admin->set_lesson_timing(session=>$session->($actor),%$values);1},$name)}
rejected(2,\%settings,'learner cannot change timing');
ok($admin->set_lesson_timing(session=>$session->(1),%settings)->{data},'administrator saves timing');
is_deeply($db->selectrow_arrayref('SELECT study_wait_seconds,answer_wait_seconds,student_available,assessment_enabled FROM academy_lessons WHERE id=1'),[12,3,1,0],'timing change does not enable assessment');
is_deeply($db->selectrow_arrayref('SELECT actor_id,lesson_id,old_study_wait,new_study_wait,old_answer_wait,new_answer_wait FROM academy_lesson_timing_audit'),[1,1,0,12,0,3],'audit contains previous and new values');
rejected(1,\%settings,'stale expected values cannot overwrite a newer update');
for my $bad ('-1','1.1','01','1e5','1000000000000000',undef,[]) {
    rejected(1,{%settings,expected_revision=>2,expected_study_wait=>12,expected_answer_wait=>3,study_wait_seconds=>$bad},'invalid timing is rejected');
}
rejected(1,{%settings,expected_revision=>2,expected_study_wait=>12,expected_answer_wait=>3,learner_id=>2},'unrecognized fields are rejected');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_lesson_timing_audit'),1,'failed changes create no audit entry');
ok($admin->set_lesson_timing(session=>$session->(1),%settings,expected_revision=>2,expected_study_wait=>12,expected_answer_wait=>3)->{data},'unchanged settings are accepted');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_lesson_timing_audit'),1,'unchanged settings create no misleading audit entry');
ok($admin->set_lesson_timing(session=>$session->(1),lesson_id=>2,expected_revision=>1,expected_study_wait=>0,expected_answer_wait=>0,study_wait_seconds=>20,answer_wait_seconds=>0)->{data},'administrator can prepare future timing');
is_deeply($db->selectrow_arrayref('SELECT student_available,assessment_enabled FROM academy_lessons WHERE id=2'),[0,0],'future lesson and assessment remain locked');
$db->disconnect;
done_testing;
