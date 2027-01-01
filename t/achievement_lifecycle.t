use strict;
use warnings;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::CourseSetup;
use Academy::Achievements;
use Academy::AchievementCatalog;
use Academy::Assessment;
my $dir=tempdir(CLEANUP=>1);my $path="$dir/fictional.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
sub open_db {my $d=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do('PRAGMA foreign_keys=ON');return $d}
my $d=open_db();
for my $id (1..8) {$d->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(?,1)',undef,$id)}
for my $pair ([1,'administrator'],[2,'professor'],[3,'professor'],[4,'learner'],[5,'learner'],[6,'administrator'],[7,'learner'],[8,'professor'],[8,'learner']) {$d->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(?,?,'active')},undef,@$pair)}
for my $id (2,3,8) {$d->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(?,'verified',1,1)},undef,$id)}
for my $id (4,5,7,8) {$d->do('INSERT INTO academy_learners(id) VALUES(?)',undef,$id)}
for my $pair ([10,2],[11,3],[12,8]) {$d->do(q{INSERT INTO academy_classes(id,professor_id,school,city,grade,academic_year,language,course,capacity) VALUES(?,?,'Fictional','City','A','2026/2027','en','Course',20)},undef,@$pair)}
for my $pair ([10,4],[11,5],[12,8]) {$d->do('INSERT INTO academy_class_members(class_id,learner_id) VALUES(?,?)',undef,@$pair);$d->do(q{INSERT INTO academy_invitations(class_id,token_digest,expires_at,state,used_by) VALUES(?,?,9999999999,'used',?)},undef,$pair->[0],sprintf('%064d',$pair->[1]),$pair->[1])}
is(Academy::CourseSetup->new(dbh=>$d)->initialize(administrator_id=>1),11,'course initialized normally');
my $svc=Academy::Achievements->new(dbh=>$d,ceo_account_id=>1);my $assessment=Academy::Assessment->new(dbh=>$d);
$assessment->ensure_initial_progress(learner_id=>4);$assessment->ensure_initial_progress(learner_id=>5);$assessment->ensure_initial_progress(learner_id=>8);
my $comp='linux.safe_start';
my $overview=$svc->overview(learner_id=>4);is(scalar @{$overview->{achievements}},11,'all eleven competencies visible');is(scalar @{$overview->{medals}},4,'all four medals visible');
ok(!grep($_->{available} || $_->{earned},@{$overview->{achievements}}),'unapproved achievements stay locked');
ok(!eval {$svc->submit(learner_id=>4,class_id=>10,competency_id=>$comp,submitted_work=>'Fictional work');1},'learner cannot submit before an approved rubric');
ok(!eval {$svc->create_rubric(administrator_id=>6,competency_id=>$comp,instructions_bs=>'Fiktivna uputa',instructions_en=>'Fictional instruction');1},'non-CEO administrator cannot create a rubric');
ok(!eval {$svc->create_rubric(administrator_id=>4,competency_id=>$comp,instructions_bs=>'Fiktivna uputa',instructions_en=>'Fictional instruction');1},'learner cannot create a rubric');
$d->do(q{CREATE TRIGGER corrupt_new_rubric AFTER INSERT ON academy_practical_rubrics BEGIN UPDATE academy_practical_rubrics SET instructions_en='altered' WHERE id=NEW.id; END});
ok(!eval {$svc->create_rubric(administrator_id=>1,competency_id=>$comp,instructions_bs=>'Izvorno',instructions_en=>'Original');1},'a stored rubric mismatch is rejected');
is($d->selectrow_array('SELECT COUNT(*) FROM academy_practical_rubrics'),0,'rubric mismatch rolls back the draft');
is($d->selectrow_array('SELECT COUNT(*) FROM academy_rubric_audit'),0,'rubric mismatch rolls back the audit');$d->do('DROP TRIGGER corrupt_new_rubric');
my $rubric=$svc->create_rubric(administrator_id=>1,competency_id=>$comp,instructions_bs=>"Fiktivna uputa č 😀 \x{fffe}",instructions_en=>"Fictional instruction \x{ffff}");
ok(!eval {$svc->approve_rubric(administrator_id=>6,rubric_id=>$rubric,expected_revision=>1);1},'non-CEO cannot approve rubric');
ok(!eval {$svc->approve_rubric(administrator_id=>1,rubric_id=>$rubric,expected_revision=>2);1},'stale rubric approval rejected');
ok($svc->approve_rubric(administrator_id=>1,rubric_id=>$rubric,expected_revision=>1),'CEO approves rubric');
ok(!eval {$svc->submit(learner_id=>4,class_id=>11,competency_id=>$comp,submitted_work=>'Fictional work');1},'learner cannot submit into another class');
my ($first)=$d->selectrow_array('SELECT lesson_id FROM academy_competency_bindings WHERE competency_id=?',undef,$comp);
for my $i (1..10) {$d->do(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(?,?,?,?,?,?,?,?,?,?,?,1,1)},undef,$first,"Pitanje $i","Question $i",('a','a','b','b','c','c','d','d'))}
$d->do('UPDATE academy_lessons SET student_available=1,assessment_enabled=1 WHERE id=?',undef,$first);
$overview=$svc->overview(learner_id=>4);my ($first_item)=grep {$_->{id} eq $comp} @{$overview->{achievements}};
ok($first_item->{available} && !$first_item->{earned},'approved assessment and rubric make practical available, not earned');
$d->do(q{CREATE TRIGGER corrupt_new_submission AFTER INSERT ON academy_practical_submissions BEGIN UPDATE academy_practical_submissions SET submitted_work='altered' WHERE id=NEW.id; END});
ok(!eval {$svc->submit(learner_id=>4,class_id=>10,competency_id=>$comp,submitted_work=>'Original work');1},'a stored practical mismatch is rejected');
is($d->selectrow_array('SELECT COUNT(*) FROM academy_practical_submissions'),0,'practical mismatch rolls back the submission');$d->do('DROP TRIGGER corrupt_new_submission');
my $submission=$svc->submit(learner_id=>4,class_id=>10,competency_id=>$comp,submitted_work=>"Fictional work č 😀 \x{fffe} \x{ffff}");
ok(!eval {$svc->submit(learner_id=>4,class_id=>10,competency_id=>$comp,submitted_work=>'Duplicate');1},'duplicate pending submission rejected');
ok(!eval {$svc->professor_submissions(professor_id=>3,class_id=>10);1},'another professor cannot read the class submission');
is($svc->professor_submissions(professor_id=>2,class_id=>10)->[0]{submitted_work},"Fictional work č 😀 \x{fffe} \x{ffff}",'authorized professor sees exact submitted Unicode');
ok(!eval {$svc->review(professor_id=>3,submission_id=>$submission,expected_revision=>1,decision=>'approved');1},'other class professor cannot approve');
ok(!eval {$svc->review(professor_id=>4,submission_id=>$submission,expected_revision=>1,decision=>'approved');1},'learner cannot approve');
ok(!eval {$svc->review(professor_id=>2,submission_id=>$submission,expected_revision=>2,decision=>'approved');1},'stale review rejected');
ok($svc->review(professor_id=>2,submission_id=>$submission,expected_revision=>1,decision=>'approved'),'verified class professor approves practical');
is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievements'),0,'practical approval alone cannot award achievement');
ok(!eval {$svc->review(professor_id=>2,submission_id=>$submission,expected_revision=>1,decision=>'approved');1},'duplicate review rejected');
sub attempt {
 my ($learner,$class,$lesson,$correct)=@_;my $id=$assessment->start_attempt(learner_id=>$learner,class_id=>$class,lesson_id=>$lesson);$assessment->read_attempt(learner_id=>$learner,attempt_id=>$id,language=>'en');
 my $items=$d->selectall_arrayref('SELECT sequence,correct_choice FROM assessment_attempt_items WHERE attempt_id=? ORDER BY sequence',{Slice=>{}},$id);
 for my $i (0..9) {my $choice=$i<$correct?$items->[$i]{correct_choice}:($items->[$i]{correct_choice}==1?2:1);$assessment->answer(learner_id=>$learner,attempt_id=>$id,sequence=>$items->[$i]{sequence},choice=>$choice)}
 return ($id,$assessment->grade(learner_id=>$learner,attempt_id=>$id));
}
my ($failed,$fail)=attempt(4,10,$first,7);is($fail->{result},'FAIL','seven correct does not pass');is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievements'),0,'failed assessment cannot award');
my ($passed,$pass)=attempt(4,10,$first,8);is($pass->{result},'PASS','eight correct passes');
is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievements WHERE learner_id=4'),1,'approved practical plus passing assessment awards once');
is($d->selectrow_array('SELECT assessment_attempt_id FROM academy_achievements WHERE learner_id=4 AND competency_id=?',undef,$comp),$passed,'award references actual passing attempt');
is($d->selectrow_array('SELECT unlocked FROM academy_progress WHERE learner_id=4 AND lesson_id=(SELECT next_lesson_id FROM academy_lessons WHERE id=?)',undef,$first),1,'existing passing assessment unlocks next lesson');
$svc->reconcile(learner_id=>4);$svc->reconcile(learner_id=>4);is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievements WHERE learner_id=4'),1,'repeated reconciliation cannot duplicate award');
my $selfsub=$svc->submit(learner_id=>8,class_id=>12,competency_id=>$comp,submitted_work=>'Fictional self work');
ok(!eval {$svc->review(professor_id=>8,submission_id=>$selfsub,expected_revision=>1,decision=>'approved');1},'dual-role professor cannot approve own work');
my $catalog=Academy::AchievementCatalog->competencies;
for my $index (1..10) {
 my $id=$catalog->[$index]{id};my ($lesson)=$d->selectrow_array('SELECT lesson_id FROM academy_competency_bindings WHERE competency_id=?',undef,$id);
 $d->do('UPDATE academy_lessons SET student_available=1,assessment_enabled=1 WHERE id=?',undef,$lesson);
 for my $i (1..100) {$d->do(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(?,?,?,?,?,?,?,?,?,?,?,1,1)},undef,$lesson,"P $index $i","Q $index $i",('a','a','b','b','c','c','d','d'))}
 my $r=$svc->create_rubric(administrator_id=>1,competency_id=>$id,instructions_bs=>'Fiktivna uputa',instructions_en=>'Fictional instruction');$svc->approve_rubric(administrator_id=>1,rubric_id=>$r,expected_revision=>1);
 my $s=$svc->submit(learner_id=>4,class_id=>10,competency_id=>$id,submitted_work=>"Fictional work for $id");$svc->review(professor_id=>2,submission_id=>$s,expected_revision=>1,decision=>'approved');
 my ($a,$result)=attempt(4,10,$lesson,8);is($result->{score},8,"$id passing assessment recorded");
 is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievements WHERE learner_id=4 AND competency_id=?',undef,$id),1,"$id earned exactly once");
 my $medals=$d->selectrow_array('SELECT COUNT(*) FROM academy_achievement_medals WHERE learner_id=4');
 my @expected_after_index=(0,0,1,1,1,1,1,1,1,2,4);
 is($medals,$expected_after_index[$index],"medal prerequisites reflect completed competencies after $id");
}
is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievement_medals WHERE learner_id=4'),4,'all four medals earned from explicit prerequisites');
my $progress=$d->selectall_arrayref('SELECT learner_id,lesson_id,unlocked FROM academy_progress ORDER BY learner_id,lesson_id');
$d->do('UPDATE academy_lessons SET position=position+100 WHERE position>=3');$d->do('UPDATE academy_lessons SET position=position-99 WHERE position>=103');$d->do('INSERT INTO academy_lessons(id,position) VALUES(999,3)');
$svc->reconcile(learner_id=>4);is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievements WHERE learner_id=4'),11,'adding a fictional lesson preserves eleven achievements');
is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievement_medals WHERE learner_id=4'),4,'adding a fictional lesson preserves medals');
is_deeply($d->selectall_arrayref('SELECT learner_id,lesson_id,unlocked FROM academy_progress ORDER BY learner_id,lesson_id'),$progress,'awards do not change prior progress');
my $pending_old=$svc->submit(learner_id=>5,class_id=>11,competency_id=>$comp,submitted_work=>'Old rubric work');
my $new_rubric=$svc->create_rubric(administrator_id=>1,competency_id=>$comp,instructions_bs=>'Novi kriterij',instructions_en=>'New criterion');
$svc->approve_rubric(administrator_id=>1,rubric_id=>$new_rubric,expected_revision=>1);
is($d->selectrow_array('SELECT status FROM academy_practical_submissions WHERE id=?',undef,$pending_old),'superseded','changing an approved rubric supersedes obsolete pending work without pretending a professor reviewed it');
ok(!eval {$svc->review(professor_id=>3,submission_id=>$pending_old,expected_revision=>1,decision=>'approved');1},'a superseded submission cannot be approved');
my $pending_new=$svc->submit(learner_id=>5,class_id=>11,competency_id=>$comp,submitted_work=>'Work against the new rubric');
ok($pending_new,'learner can submit against the replacement rubric');
ok($svc->review(professor_id=>3,submission_id=>$pending_new,expected_revision=>1,decision=>'approved'),'class professor can approve replacement work');
ok(!eval {$svc->submit(learner_id=>5,class_id=>11,competency_id=>$comp,submitted_work=>'Unnecessary duplicate');1},'already approved work cannot be submitted again for the same rubric');

$d->do(q{CREATE TRIGGER fail_award BEFORE INSERT ON academy_achievements BEGIN SELECT RAISE(ABORT,'fictional award failure'); END});
my ($retry_attempt,$retry_result)=attempt(5,11,$first,8);
is($retry_result->{score},8,'award storage failure does not undo a passing assessment');
is($d->selectrow_array('SELECT state FROM assessment_attempts WHERE id=?',undef,$retry_attempt),'graded','assessment remains graded when award update fails');
is($d->selectrow_array('SELECT unlocked FROM academy_progress WHERE learner_id=5 AND lesson_id=(SELECT next_lesson_id FROM academy_lessons WHERE id=?)',undef,$first),1,'award failure does not undo the original lesson unlock');
is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievements WHERE learner_id=5'),0,'failed award update leaves no partial award');
$d->do('DROP TRIGGER fail_award');$svc->reconcile(learner_id=>5);
is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievements WHERE learner_id=5'),1,'successful reconciliation awards after recovery');

is($d->selectrow_array('SELECT COUNT(*) FROM academy_achievements WHERE learner_id=4'),11,'rubric replacement preserves already earned achievements');
$d->disconnect;$d=open_db();$svc=Academy::Achievements->new(dbh=>$d,ceo_account_id=>1);$overview=$svc->overview(learner_id=>4);
is(scalar(grep {$_->{earned}} @{$overview->{achievements}}),11,'achievement records survive restart');is(scalar(grep {$_->{earned}} @{$overview->{medals}}),4,'medal records survive restart');
$d->disconnect;done_testing;
