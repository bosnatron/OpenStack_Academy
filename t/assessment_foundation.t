use strict;
use warnings;
use Test::More;
use DBI;
use Academy::Assessment;

# Fictional questions and in-memory SQLite only. This service is not an HTTP API.
my $db = DBI->connect('dbi:SQLite:dbname=:memory:', '', '', {RaiseError=>1, PrintError=>0, AutoCommit=>1});
$db->do('PRAGMA foreign_keys=ON');
open my $migration, '<', 'migrations/001_assessment_foundation.sql' or die $!;
local $/; my $sql=<$migration>; close $migration;
$sql =~ s/^--[^\n]*\n//mg;
$db->do($_) for grep { /\S/ } split /;/, $sql;
open my $revision_migration, '<', 'migrations/018_question_revision_audit.sql' or die $!;
my $revision_sql=<$revision_migration>;close $revision_migration;$db->do($_) for grep {/\S/} split /;/,$revision_sql;
my $engine=Academy::Assessment->new(dbh=>$db);
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
$db->do("INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'learner','active'),(2,'learner','active')");
$db->do('INSERT INTO academy_learners(id) VALUES(1),(2)');

# Additional schema and approval fixtures required by current admission policy.
{ open my $f,'<','migrations/002_school_foundation.sql' or die $!; local $/; my $sql=<$f>; close $f; $sql =~ s/^--[^\n]*\n//mg; $db->do($_) for grep {/\S/} split /;/,$sql; }
{ open my $f,'<','migrations/025_independent_admission.sql' or die $!; local $/; my $sql=<$f>; close $f; $sql =~ s/^--[^\n]*\n//mg; $db->do($_) for grep {/\S/} split /;/,$sql; }
{ open my $f,'<','migrations/027_competency_bindings.sql' or die $!; local $/; my $sql=<$f>; close $f; $sql =~ s/^--[^\n]*\n//mg; $db->do($_) for grep {/\S/} split /;/,$sql; }
$db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES (1,'approved',1,1),(2,'approved',1,1)});

$db->do('INSERT INTO academy_lessons(id,position,assessment_enabled,student_available) VALUES(2,2,1,0)');
$db->do('INSERT INTO academy_lessons(id,position,next_lesson_id,assessment_enabled,student_available) VALUES(1,1,2,1,1)');
$db->do('INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(1,1,1),(2,1,1)');
my $insert=$db->prepare(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,
  choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved)
  VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)});
sub add_questions {
    my ($lesson,$start,$end,$approved)=@_;
    for my $n ($start..$end) {
        $insert->execute($lesson,"Pitanje $n","Question $n",'A bs','A en','B bs','B en','C bs','C en','D bs','D en',1,$approved);
    }
}
sub fails_like (&$) { my ($code,$msg)=@_; my $ok=eval {$code->(); 1}; ok(!$ok,$msg) }
add_questions(1,1,9,1);
fails_like { $engine->start_attempt(learner_id=>1,lesson_id=>1) } 'nine approved first-lesson questions cannot start';
add_questions(1,10,10,0);
fails_like { $engine->start_attempt(learner_id=>1,lesson_id=>1) } 'an unapproved question cannot complete the bank';
$db->do('UPDATE assessment_questions SET approved=1 WHERE lesson_id=1');
my $attempt=$engine->start_attempt(learner_id=>1,lesson_id=>1);
is($engine->start_attempt(learner_id=>1,lesson_id=>1),$attempt,'refresh resumes original attempt');
my $bs=$engine->read_attempt(learner_id=>1,attempt_id=>$attempt,language=>'bs');
my $en=$engine->read_attempt(learner_id=>1,attempt_id=>$attempt,language=>'en');
is(scalar @{$bs->{questions}},10,'ten questions returned');
is_deeply([map $_->{sequence}, @{$bs->{questions}}],[map $_->{sequence}, @{$en->{questions}}],'language switch preserves selected order');
ok(!grep(exists $_->{correct_choice},@{$bs->{questions}}),'answer keys are absent from learner view');
fails_like { $engine->read_attempt(learner_id=>2,attempt_id=>$attempt,language=>'en') } 'other learner cannot read attempt';
fails_like { $engine->answer(learner_id=>2,attempt_id=>$attempt,sequence=>1,choice=>1) } 'other learner cannot answer';
fails_like { $engine->grade(learner_id=>2,attempt_id=>$attempt) } 'other learner cannot grade';
fails_like { $engine->read_attempt(learner_id=>1,attempt_id=>$attempt,language=>'en; DROP TABLE academy_lessons') } 'unsupported language rejected';
fails_like { $engine->answer(learner_id=>1,attempt_id=>$attempt,sequence=>1,choice=>5) } 'invalid answer rejected';
fails_like { $engine->grade(learner_id=>1,attempt_id=>$attempt) } 'incomplete attempt cannot be graded';
is($engine->read_attempt(learner_id=>1,attempt_id=>$attempt,language=>'bs')->{state},'open','failed grading does not complete the attempt');
for my $n (1..10) { $engine->answer(learner_id=>1,attempt_id=>$attempt,sequence=>$n,choice=>($n<=7 ? 1 : 2)) }
is($engine->read_attempt(learner_id=>1,attempt_id=>$attempt,language=>'en')->{questions}[6]{selected_choice},1,'answer persists across languages');
is_deeply($engine->grade(learner_id=>1,attempt_id=>$attempt),{score=>7,result=>'FAIL'},'seven answers fail');
is_deeply($engine->grade(learner_id=>1,attempt_id=>$attempt),{score=>7,result=>'FAIL'},'repeated grading returns original result');
fails_like { $engine->answer(learner_id=>1,attempt_id=>$attempt,sequence=>1,choice=>1) } 'graded attempt cannot be modified';
ok(!$db->selectrow_array('SELECT 1 FROM academy_progress WHERE learner_id=1 AND lesson_id=2'),'failure does not unlock next lesson');
for my $score (0..10) {
    my $id=$engine->start_attempt(learner_id=>1,lesson_id=>1);
    $engine->read_attempt(learner_id=>1,attempt_id=>$id,language=>'bs');
    for my $n (1..10) { $engine->answer(learner_id=>1,attempt_id=>$id,sequence=>$n,choice=>($n<=$score?1:2)) }
    my $got=$engine->grade(learner_id=>1,attempt_id=>$id);
    my $want=$score<8?'FAIL':$score==8?'PASS':$score==9?'ALMOST PERFECT':'PERFECT';
    is_deeply($got,{score=>$score,result=>$want},"score $score has correct category");
}
ok($db->selectrow_array('SELECT unlocked FROM academy_progress WHERE learner_id=1 AND lesson_id=2'),'passing records next lesson eligibility');
fails_like { $engine->start_attempt(learner_id=>1,lesson_id=>2) } 'unreleased next lesson stays locked';
$db->do('UPDATE academy_lessons SET student_available=1 WHERE id=2');
add_questions(2,1,99,1);
fails_like { $engine->start_attempt(learner_id=>1,lesson_id=>2) } 'later lesson needs 100 approved questions';
add_questions(2,100,100,1);
my $later=$engine->start_attempt(learner_id=>1,lesson_id=>2);
ok($later,'later lesson with 100 approved questions opens');
my ($distinct)=$db->selectrow_array('SELECT COUNT(DISTINCT question_id) FROM assessment_attempt_items WHERE attempt_id=?',undef,$later);
is($distinct,10,'later attempt contains ten distinct questions');
$engine->read_attempt(learner_id=>1,attempt_id=>$later,language=>'en');
$db->do('UPDATE assessment_questions SET correct_choice=2 WHERE lesson_id=2');
for my $n (1..10) { $engine->answer(learner_id=>1,attempt_id=>$later,sequence=>$n,choice=>1) }
is($engine->grade(learner_id=>1,attempt_id=>$later)->{score},10,'original answer snapshots survive question-bank edits');
$db->do('UPDATE academy_lessons SET study_wait_seconds=60,answer_wait_seconds=60 WHERE id=2');
fails_like { $engine->start_attempt(learner_id=>1,lesson_id=>2) } 'configured study wait requires study start';
my $study=$engine->begin_study(learner_id=>1,lesson_id=>2);
is($study->{available_at}-$study->{started_at},60,'study wait records configured duration');
fails_like { $engine->start_attempt(learner_id=>1,lesson_id=>2) } 'study wait blocks early attempt';
$db->do("UPDATE academy_study_sessions SET started_at=started_at-61 WHERE learner_id=1 AND lesson_id=2");
my $timed=$engine->start_attempt(learner_id=>1,lesson_id=>2);
fails_like { $engine->answer(learner_id=>1,attempt_id=>$timed,sequence=>1,choice=>2) } 'unpresented question cannot be answered';
$engine->read_attempt(learner_id=>1,attempt_id=>$timed,language=>'en');
fails_like { $engine->answer(learner_id=>1,attempt_id=>$timed,sequence=>1,choice=>2) } 'configured answer wait blocks early answer';
my ($shown)=$db->selectrow_array('SELECT presented_at FROM assessment_attempt_items WHERE attempt_id=? AND sequence=1',undef,$timed);
$engine->read_attempt(learner_id=>1,attempt_id=>$timed,language=>'bs');
is($db->selectrow_array('SELECT presented_at FROM assessment_attempt_items WHERE attempt_id=? AND sequence=1',undef,$timed),$shown,'language switch does not reset answer timer');
$db->do('UPDATE assessment_attempt_items SET presented_at=presented_at-61 WHERE attempt_id=?',undef,$timed);
ok($engine->answer(learner_id=>1,attempt_id=>$timed,sequence=>1,choice=>2),'answer succeeds after configured wait');
$db->do('UPDATE academy_lessons SET student_available=0 WHERE id=2');
fails_like { $engine->answer(learner_id=>1,attempt_id=>$timed,sequence=>2,choice=>2) } 'withdrawing lesson availability blocks new answers';
done_testing;
