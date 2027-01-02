use strict;
use warnings;
use utf8;
use Test::More;
use DBI;
use Academy::School;
use Academy::Assessment;

# Fictional identities, all fixture-local. No login or provider is enabled.
my $db=DBI->connect('dbi:SQLite:dbname=:memory:','','',{RaiseError=>1,PrintError=>0,AutoCommit=>1,sqlite_unicode=>1});
$db->do('PRAGMA foreign_keys=ON');
for my $file ('migrations/001_assessment_foundation.sql','migrations/002_school_foundation.sql','migrations/018_question_revision_audit.sql') {
    open my $fh,'<',$file or die $!; local $/; my $sql=<$fh>; close $fh; $sql =~ s/^--[^\n]*\n//mg; $db->do($_) for grep {/\S/} split /;/,$sql;
}
{ open my $fh,'<','migrations/020_class_revision.sql' or die $!;local $/;my $sql=<$fh>;close $fh;$db->{sqlite_allow_multiple_statements}=1;$db->do($sql);$db->{sqlite_allow_multiple_statements}=0; }
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1),(3,1),(4,1),(5,1),(6,1),(7,1),(8,1),(9,0)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES
 (1,'professor','active'),(2,'professor','active'),(3,'professor','active'),
 (4,'learner','active'),(5,'learner','active'),(6,'learner','active'),
 (7,'administrator','active'),(8,'learner','active'),(9,'learner','active')});
$db->do('INSERT INTO academy_learners(id) VALUES(4),(5),(6),(8),(9)');
$db->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(1,'verified',7,1),(3,'verified',7,1)});

# Additional schema and approval fixtures required by current admission policy.
{ open my $f,'<','migrations/025_independent_admission.sql' or die $!; local $/; my $sql=<$f>; close $f; $sql =~ s/^--[^\n]*\n//mg; $db->do($_) for grep {/\S/} split /;/,$sql; }
{ open my $f,'<','migrations/026_study_time_registration.sql' or die $!; local $/; my $sql=<$f>; close $f; $db->{sqlite_allow_multiple_statements}=1;$db->do($sql);$db->{sqlite_allow_multiple_statements}=0; }
$db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES (4,'approved',1,7),(8,'approved',1,7)});
my $school=Academy::School->new(dbh=>$db);
my $revision=sub {my ($id)=@_;return $db->selectrow_array('SELECT revision FROM academy_classes WHERE id=?',undef,$id)};
sub fails (&$) {my($c,$msg)=@_;my $ok=eval {$c->();1};ok(!$ok,$msg)}
my %fiction=(school=>'Elektrotehnička škola Sarajevo',city=>'Sarajevo',grade=>'III-1',academic_year=>'2026/2027',language=>'bs',course=>'Linux',capacity=>1);
fails { $school->create_class(professor_id=>2,%fiction) } 'unverified professor cannot create a class';
fails { $school->create_class(professor_id=>4,%fiction) } 'learner cannot create a professor class';
fails { $school->create_class(professor_id=>1,%fiction,academic_year=>'2026/2029') } 'nonconsecutive academic year rejected';
my $class=$school->create_class(professor_id=>1,%fiction);
ok($class,'verified professor creates fictional class');
my $other=$school->create_class(professor_id=>3,%fiction);
fails { $school->class_report(professor_id=>3,class_id=>$class) } 'other professor cannot inspect class';
fails { $school->issue_invitation(professor_id=>3,class_id=>$class,expires_at=>time+300) } 'other professor cannot issue invite';
fails { $school->issue_invitation(professor_id=>1,class_id=>$class,expires_at=>1) } 'already expired invite rejected';
my $revoked=$school->issue_invitation(professor_id=>1,class_id=>$class,expires_at=>time+300);
ok($school->revoke_invitation(professor_id=>1,class_id=>$class,invitation_id=>$revoked->{id}),'owner can revoke invitation');
fails { $school->redeem_invitation(learner_id=>4,token=>$revoked->{token}) } 'revoked invite cannot enroll';
my $invite=$school->issue_invitation(professor_id=>1,class_id=>$class,expires_at=>time+300);
is(length($invite->{token}),64,'invite uses 32 bytes represented in hex');
my ($stored)=$db->selectrow_array('SELECT token_digest FROM academy_invitations WHERE id=?',undef,$invite->{id});
isnt($stored,$invite->{token},'database stores digest rather than bearer token');
fails { $school->redeem_invitation(learner_id=>9,token=>$invite->{token}) } 'unverified identity cannot enroll';
is($school->redeem_invitation(learner_id=>4,token=>$invite->{token}),$class,'verified learner can redeem invite');
fails { $school->update_class(professor_id=>3,class_id=>$class,expected_revision=>$revision->($class),%fiction) } 'other professor cannot update class';
fails { $school->update_class(professor_id=>1,class_id=>$class,expected_revision=>$revision->($class),%fiction,capacity=>0) } 'zero capacity is rejected';
ok($school->update_class(professor_id=>1,class_id=>$class,expected_revision=>$revision->($class),%fiction,city=>'Mostar',capacity=>2),'owner can update class details');
is($db->selectrow_array('SELECT city FROM academy_classes WHERE id=?',undef,$class),'Mostar','updated city persists');
ok($school->update_class(professor_id=>1,class_id=>$class,expected_revision=>$revision->($class),%fiction),'owner can restore class capacity');
fails { $school->redeem_invitation(learner_id=>5,token=>$invite->{token}) } 'invitation is single-use';
my $excess=$school->issue_invitation(professor_id=>1,class_id=>$class,expires_at=>time+300);
my $listed=$school->list_invitations(professor_id=>1,class_id=>$class);
is(scalar @$listed,3,'owner can list invitations');
ok(!grep(exists($_->{token}) || exists($_->{token_digest}),@$listed),'invitation listing discloses no bearer material');
fails { $school->list_invitations(professor_id=>3,class_id=>$class) } 'other professor cannot list invitations';
fails { $school->redeem_invitation(learner_id=>5,token=>$excess->{token}) } 'class capacity is enforced';
is($db->selectrow_array('SELECT state FROM academy_invitations WHERE id=?',undef,$excess->{id}),'open','capacity failure rolls back invite consumption');
ok($school->update_class(professor_id=>3,class_id=>$other,expected_revision=>$revision->($other),%fiction,capacity=>2),'other owner can enlarge own class');
for my $learner (5,6) {
    my $entry=$school->issue_invitation(professor_id=>3,class_id=>$other,expires_at=>time+300);
    is($school->redeem_invitation(learner_id=>$learner,token=>$entry->{token}),$other,'learner joins second class');
}
fails { $school->update_class(professor_id=>3,class_id=>$other,expected_revision=>$revision->($other),%fiction,capacity=>1) } 'capacity cannot fall below existing enrollment';
is($db->selectrow_array('SELECT capacity FROM academy_classes WHERE id=?',undef,$other),2,'failed capacity update leaves prior capacity intact');
my $suspended=$school->issue_invitation(professor_id=>3,class_id=>$other,expires_at=>time+300);
$db->do(q{UPDATE academy_professor_verifications SET status='revoked' WHERE professor_id=3});
fails { $school->redeem_invitation(learner_id=>6,token=>$suspended->{token}) } 'revoked professor invitation cannot be redeemed';
$db->do('INSERT INTO academy_lessons(id,position) VALUES(1,1)');
$db->do(q{INSERT INTO assessment_attempts(learner_id,lesson_id,class_id,state,score,result,graded_at) VALUES(4,1,?,'graded',8,'PASS',1),(4,1,NULL,'graded',9,'ALMOST PERFECT',1),(8,1,NULL,'graded',10,'PERFECT',1)},undef,$class);
my $report=$school->class_report(professor_id=>1,class_id=>$class);
is_deeply([map $_->{learner_id}, @{$report->{members}}],[4],'report lists only the class member');
is_deeply([map $_->{learner_id}, @{$report->{results}}],[4],'report excludes independent learner results');
is_deeply([map $_->{score}, @{$report->{results}}],[8],'report also excludes prior independent work by a current class member');
fails { $school->class_report(professor_id=>2,class_id=>$class) } 'unverified professor cannot inspect report';
$db->do('UPDATE academy_lessons SET assessment_enabled=1,student_available=1 WHERE id=1');
$db->do('INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(4,1,1),(8,1,1)');
my $q=$db->prepare(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(1,?,?,?,?,?,?,?,?,?,?,1,1)});
for my $n (1..10) { $q->execute("Pitanje $n","Question $n",'a','a','b','b','c','c','d','d') }
my $assessment=Academy::Assessment->new(dbh=>$db);
fails { $assessment->start_attempt(learner_id=>8,lesson_id=>1,class_id=>$class) } 'independent learner cannot start attempt in an unrelated class';
my $class_attempt=$assessment->start_attempt(learner_id=>4,lesson_id=>1,class_id=>$class);
my $own_attempt=$assessment->start_attempt(learner_id=>4,lesson_id=>1);
isnt($class_attempt,$own_attempt,'class and independent attempts retain distinct contexts');
$assessment->read_attempt(learner_id=>4,attempt_id=>$class_attempt,language=>'bs');
fails { $school->remove_member(professor_id=>3,class_id=>$class,learner_id=>4) } 'other professor cannot remove a class member';
ok($school->remove_member(professor_id=>1,class_id=>$class,learner_id=>4),'class owner can remove a class member');
fails { $assessment->answer(learner_id=>4,attempt_id=>$class_attempt,sequence=>1,choice=>1) } 'removed member cannot change a class attempt';
ok($assessment->read_attempt(learner_id=>4,attempt_id=>$own_attempt,language=>'bs'),'independent attempt remains available to its learner');
$db->do('UPDATE academy_accounts SET active=0 WHERE id=4');
fails { $school->redeem_invitation(learner_id=>4,token=>$excess->{token}) } 'disabled learner account is rejected';
fails { $school->archive_class(professor_id=>3,class_id=>$class,expected_revision=>$revision->($class)) } 'other professor cannot archive a class';
ok($school->archive_class(professor_id=>1,class_id=>$class,expected_revision=>$revision->($class)),'class owner can archive class');
fails { $school->redeem_invitation(learner_id=>5,token=>$excess->{token}) } 'invitation for archived class cannot enroll';
fails { $school->class_report(professor_id=>1,class_id=>$class) } 'archived class is not exposed as active';
done_testing;
