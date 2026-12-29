use strict;
use warnings;
use Test::More;
use DBI;
use Academy::Governance;
use Academy::School;
my $db=DBI->connect('dbi:SQLite:dbname=:memory:','','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
for my $file (map {"migrations/00${_}_".($_==1?'assessment':$_==2?'school':'governance')."_foundation.sql"} 1..3) {
 open my $fh,'<',$file or die $!;local $/;my $sql=<$fh>;close $fh;$sql=~s/^--[^\n]*\n//mg;$db->do($_) for grep {/\S/} split /;/,$sql;
}
{ open my $fh,'<','migrations/006_content_audit_foundation.sql' or die $!;local $/;my $sql=<$fh>;close $fh;$sql=~s/^--[^\n]*\n//mg;$db->do($_) for grep {/\S/} split /;/,$sql; }
{ open my $fh,'<','migrations/018_question_revision_audit.sql' or die $!;local $/;my $sql=<$fh>;close $fh;$sql=~s/^--[^\n]*\n//mg;$db->do($_) for grep {/\S/} split /;/,$sql; }
$db->do('ALTER TABLE academy_accounts ADD COLUMN auth_generation INTEGER NOT NULL DEFAULT 0');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1),(3,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'professor','active'),(3,'learner','active')});
$db->do('INSERT INTO academy_learners(id) VALUES(3)');
$db->do('INSERT INTO academy_lessons(id,position) VALUES(1,1)');
my $gov=Academy::Governance->new(dbh=>$db,ceo_account_id=>1);my $school=Academy::School->new(dbh=>$db);
my %cls=(school=>'Fictional School',city=>'Sarajevo',grade=>'III-1',academic_year=>'2026/2027',language=>'bs',course=>'Linux',capacity=>24);
my $ok=eval {$gov->set_professor_verification(administrator_id=>2,professor_id=>2,expected_status=>'active',expected_generation=>0,status=>'verified');1};ok(!$ok,'professor cannot approve themselves');
ok($gov->set_professor_verification(administrator_id=>1,professor_id=>2,expected_status=>'active',expected_generation=>0,status=>'verified'),'administrator can approve professor');
ok($school->create_class(professor_id=>2,%cls),'approved professor can create class');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_admin_audit'),1,'approval is audited');
my $before=$db->selectrow_array('SELECT COUNT(*) FROM academy_progress');
is_deeply($gov->preview_questions(administrator_id=>1,lesson_id=>1,language=>'en'),[],'admin can preview an unreleased empty bank');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_progress'),$before,'preview leaves student progress unchanged');
is($db->selectrow_array('SELECT COUNT(*) FROM assessment_attempts'),0,'preview creates no assessment attempt');
$ok=eval {$gov->preview_questions(administrator_id=>3,lesson_id=>1);1};ok(!$ok,'learner cannot use admin preview');
ok($gov->set_professor_verification(administrator_id=>1,professor_id=>2,expected_status=>'active',expected_generation=>0,status=>'revoked'),'administrator can revoke approval');
$ok=eval {$school->create_class(professor_id=>2,%cls);1};ok(!$ok,'revoked professor cannot create class');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_admin_audit'),2,'revocation is audited');
my %q=(lesson_id=>1,prompt_bs=>'Fiktivno pitanje',prompt_en=>'Fictional question',
 choice1_bs=>'A',choice1_en=>'A',choice2_bs=>'B',choice2_en=>'B',
 choice3_bs=>'C',choice3_en=>'C',choice4_bs=>'D',choice4_en=>'D',correct_choice=>2);
$ok=eval {$gov->create_question(administrator_id=>3,%q);1};ok(!$ok,'learner cannot add question');
my $question=$gov->create_question(administrator_id=>1,%q);
ok($question,'administrator can add bilingual fictional question');
is($db->selectrow_array('SELECT approved FROM assessment_questions WHERE id=?',undef,$question),0,'new question is not approved by default');
is($gov->preview_questions(administrator_id=>1,lesson_id=>1,language=>'bs')->[0]{prompt},'Fiktivno pitanje','administrator sees Bosnian draft');
is($gov->preview_questions(administrator_id=>1,lesson_id=>1,language=>'en')->[0]{prompt},'Fictional question','administrator sees English draft');
$ok=eval {$gov->set_question_approval(administrator_id=>3,question_id=>$question,expected_revision=>1,approved=>1);1};ok(!$ok,'learner cannot approve question');
ok($gov->set_question_approval(administrator_id=>1,question_id=>$question,expected_revision=>1,approved=>1),'administrator approves question');
is($db->selectrow_array('SELECT approved FROM assessment_questions WHERE id=?',undef,$question),1,'approval is recorded');
ok($gov->set_question_approval(administrator_id=>1,question_id=>$question,expected_revision=>2,approved=>0),'administrator withdraws question');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_content_audit'),3,'creation, approval and withdrawal are audited');
$ok=eval {$gov->create_question(administrator_id=>1,%q,correct_choice=>5);1};ok(!$ok,'invalid answer choice is rejected');
$ok=eval {$gov->create_question(administrator_id=>1,%q,prompt_bs=>'');1};ok(!$ok,'missing translation is rejected');
done_testing;
