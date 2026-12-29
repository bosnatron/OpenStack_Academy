use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use JSON::PP ();
use Academy::Migrations;
use Academy::SessionRegistry;
use Academy::Portal;

my $dir=tempdir(CLEANUP=>1);my $path="$dir/inventory.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1),(3,1),(4,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES
 (1,'administrator','active'),(2,'professor','active'),(3,'learner','active'),(4,'professor','pending')});
$db->do(q{INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES
 (1,'fictional-admin','admin\@example.test','secret-hash-canary'),(3,'fictional-learner','learner\@example.test','secret-hash-canary')});
$db->do('INSERT INTO academy_learners(id) VALUES(3)');
$db->do(q{INSERT INTO academy_classes(id,professor_id,school,city,grade,academic_year,language,course,capacity)
 VALUES(1,2,'Example A','Mostar','I-1','2026/2027','bs','Linux',20),(2,4,'Example B','Sarajevo','I-2','2026/2027','en','Linux',20)});
$db->do('INSERT INTO academy_class_members(class_id,learner_id) VALUES(1,3)');
$db->do(q{INSERT INTO academy_invitations(id,class_id,token_digest,expires_at) VALUES(1,1,'secret-token-canary',9999)});
$db->do('INSERT INTO academy_lessons(id,position,student_available) VALUES(1,1,1)');
$db->do(q{INSERT INTO assessment_attempts(id,learner_id,lesson_id,state) VALUES(1,3,1,'open')});
my %opts=(dbh=>$db,max_age=>600,idle_timeout=>120,clock=>sub{1000},ceo_account_id=>1);
my $registry=Academy::SessionRegistry->new(%opts);my $portal=Academy::Portal->new(%opts);
my @sid=map {"fictional-inventory-session-00$_"} 1..4;
for my $i (1..4) {$registry->register(session_id=>$sid[$i-1],context=>{account_id=>$i,generation=>0,issued_at=>900,last_seen=>950})}
sub list {my ($id,$kind,$after)=@_;$portal->execute($sid[$id-1],'administrator.inventory',{kind=>$kind,defined($after)?(after_id=>$after):()})->{data}}
is(scalar @{list(1,'accounts')},4,'administrator sees account inventory');
is_deeply([map {$_->{id}} @{list(1,'professor_requests')}],[2,4],'professor inventory includes pending and active roles');
is_deeply([map {$_->{id}} @{list(1,'classes')}],[1,2],'administrator sees both fictional classes');
is(list(1,'classes')->[0]{members},1,'class membership count is accurate');
is(list(1,'invitations')->[0]{state},'open','invitation state is visible');
is(list(1,'lessons')->[0]{assessment_enabled},0,'disabled assessment remains visible as disabled');
is(list(1,'results')->[0]{learner_id},3,'administrator can inspect attempt metadata');
is_deeply(list(1,'questions'),[],'empty question inventory is supported');
$db->do(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(1,?,?,?,?,?,?,?,?,?,?,2,0)},undef,
 'Primjer','Fictional <script>text</script>','a','a','b','b','c','c','d','d');
my $question=list(1,'questions')->[0];
is($question->{prompt_en},'Fictional <script>text</script>','administrator inventory contains the exact question text for review');
is($question->{correct_choice},2,'administrator can inspect the answer key before approval');
is_deeply([map {$_->{id}} @{list(1,'accounts',2)}],[3,4],'cursor paginates without duplicates');
my $json=JSON::PP->new->encode([map {list(1,$_)} qw(accounts professor_requests classes invitations lessons results questions)]);
unlike($json,qr/secret-(?:hash|token)-canary/,'inventory excludes password and invitation secrets');
for my $id (2,3,4) {ok(!eval {list($id,'accounts');1},'non-administrator cannot inspect accounts')}
ok(!eval {list(1,'accounts; DROP TABLE academy_accounts');1},'unknown inventory type is rejected');
for my $bad ('-1','1 OR 1=1','01',[], '1234567890123456789') {
    ok(!eval {list(1,'accounts',$bad);1},'invalid pagination cursor rejected');
}
ok(!eval {$portal->execute($sid[0],'administrator.inventory',{kind=>'accounts',administrator_id=>2});1},'caller cannot provide an actor ID');
$db->do(q{UPDATE academy_account_roles SET status='revoked' WHERE account_id=1 AND role='administrator'});
ok(!eval {list(1,'accounts');1},'revocation takes effect on the next request');
$db->disconnect;
done_testing;
