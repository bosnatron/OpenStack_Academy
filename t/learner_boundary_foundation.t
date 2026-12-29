use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::Learner;

my $dir=tempdir(CLEANUP=>1);my $path="$dir/learner.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'learner','active'),(2,'learner','active')});
$db->do('INSERT INTO academy_learners(id) VALUES(1),(2)');
# Prior positive controls use explicitly approved fictional learners.
$db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES (1,'approved',1,1),(2,'approved',1,1)});
$db->do('INSERT INTO academy_lessons(id,position,student_available,assessment_enabled) VALUES(1,1,1,1)');
$db->do('INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(1,1,1),(2,1,1)');
$db->do(q{INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(1,'one','one@example.test','fixture')});
my $q=$db->prepare(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(1,?,?,?,?,?,?,?,?,?,?,1,1)});
for my $n (1..10) {$q->execute("Pitanje $n","Question $n",'a','a','b','b','c','c','d','d')}
my $api=Academy::Learner->new(dbh=>$db,max_age=>600,idle_timeout=>120,clock=>sub{1000});
my $one={account_id=>1,generation=>0,issued_at=>900,last_seen=>950};
my $two={account_id=>2,generation=>0,issued_at=>900,last_seen=>950};
my $first=$api->start_attempt(session=>$one,lesson_id=>1)->{data};
my $second=$api->start_attempt(session=>$two,lesson_id=>1)->{data};
ok($first && $second && $first!=$second,'separate server sessions create separate attempts');
my $english=$api->read_attempt(session=>$one,attempt_id=>$first,language=>'en');
is(scalar @{$english->{data}{questions}},10,'owner can read the attempt');
is($english->{last_seen},1000,'caller receives the updated activity time');
ok(!grep(exists $_->{correct_choice},@{$english->{data}{questions}}),'answer keys are withheld');
sub denied (&$) {my($f,$msg)=@_;my $ok=eval {$f->();1};ok(!$ok,$msg)}
denied {$api->read_attempt(session=>$one,attempt_id=>$second,language=>'en')} 'learner cannot read another learner attempt';
denied {$api->answer(session=>$one,attempt_id=>$second,sequence=>1,choice=>1)} 'learner cannot answer another learner attempt';
denied {$api->start_attempt(session=>$one,learner_id=>2,lesson_id=>1)} 'caller cannot supply another learner identity';
$db->do(q{UPDATE academy_local_identities SET password_hash='changed' WHERE account_id=1});
denied {$api->answer(session=>$one,attempt_id=>$first,sequence=>1,choice=>1)} 'password change invalidates the old session at the action';
my $gen=$db->selectrow_array('SELECT auth_generation FROM academy_accounts WHERE id=1');
my $fresh={%$one,generation=>$gen};
ok($api->answer(session=>$fresh,attempt_id=>$first,sequence=>1,choice=>1)->{data},'fresh session can answer own attempt');
is($db->selectrow_array('SELECT selected_choice FROM assessment_attempt_items WHERE attempt_id=? AND sequence=1',undef,$first),1,'answer persisted');
my $overview=$api->overview(session=>$fresh)->{data};
is_deeply([map {$_->{id}} @{$overview->{attempts}}],[$first],'overview contains only the authenticated learner attempts');
is($overview->{lessons}[0]{unlocked},1,'overview includes the learner lesson status');
ok(!exists $overview->{attempts}[0]{correct_choice},'overview does not expose answer keys');
denied {$api->overview(session=>$fresh,learner_id=>2)} 'overview cannot be redirected to another learner';
denied {$api->overview(session=>$one)} 'overview rejects a revoked session';
$db->disconnect;
done_testing;
