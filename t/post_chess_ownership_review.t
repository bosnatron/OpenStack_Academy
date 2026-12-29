use strict;use warnings;use Test::More;use File::Temp qw(tempdir);use DBI;use Academy::Migrations;use Academy::SessionRegistry;use Academy::Portal;
my $dir=tempdir(CLEANUP=>1);my $path="$dir/site.sqlite";Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0});$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1),(3,1)');$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'administrator','active'),(3,'administrator','active')});$db->do('INSERT INTO academy_lessons(id,position) VALUES(1,1)');
my %opt=(dbh=>$db,max_age=>600,idle_timeout=>120,clock=>sub{1000},ceo_account_id=>1);my $r=Academy::SessionRegistry->new(%opt);my $p=Academy::Portal->new(%opt);my @s=map {"fictional-ownership-session-$_"} 1..3;for my $i (1..3){$r->register(session_id=>$s[$i-1],context=>{account_id=>$i,generation=>0,issued_at=>900,last_seen=>950})}
my %q=(lesson_id=>1,prompt_bs=>'Original',prompt_en=>'Original',choice1_bs=>'a',choice1_en=>'a',choice2_bs=>'b',choice2_en=>'b',choice3_bs=>'c',choice3_en=>'c',choice4_bs=>'d',choice4_en=>'d',correct_choice=>1);
my $own=$p->execute($s[1],'administrator.create_question',\%q)->{data};my $other=$p->execute($s[2],'administrator.create_question',\%q)->{data};
$db->do(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(1,'Original','Original','a','a','b','b','c','c','d','d',1,0)});my $unknown=$db->sqlite_last_insert_rowid;
my %u=%q;delete $u{lesson_id};$u{prompt_en}='Updated';$u{expected_revision}=1;
for my $pair ([$other,'other'],[$unknown,'unattributed']) {my($id,$label)=@$pair;ok(!eval{$p->execute($s[1],'administrator.update_question',{%u,question_id=>$id});1},"ordinary administrator cannot edit $label draft");$db->do(q{UPDATE assessment_questions SET prompt_en='Original',approved=0,revision=1 WHERE id=?},undef,$id);ok(!eval{$p->execute($s[1],'administrator.set_question_approval',{question_id=>$id,expected_revision=>1,approved=>1});1},"ordinary administrator cannot approve $label draft");is_deeply($db->selectrow_arrayref('SELECT prompt_en,approved,revision FROM assessment_questions WHERE id=?',undef,$id),['Original',0,1],"$label draft unchanged");}
ok($p->execute($s[1],'administrator.update_question',{%u,question_id=>$own})->{data},'owner edits own draft');ok($p->execute($s[1],'administrator.set_question_approval',{question_id=>$own,expected_revision=>2,approved=>1})->{data},'owner approves own draft');
ok(!eval{$p->execute($s[2],'administrator.update_question',{%u,question_id=>$own,expected_revision=>3});1},'another administrator cannot edit an approved question into an owned draft');
ok(!eval{$p->execute($s[2],'administrator.set_question_approval',{question_id=>$own,expected_revision=>3,approved=>0});1},'another administrator cannot withdraw an approved question into an owned draft');
ok($p->execute($s[1],'administrator.set_question_approval',{question_id=>$own,expected_revision=>3,approved=>0})->{data},'owner can withdraw own approved question');
ok($p->execute($s[1],'administrator.update_question',{%u,question_id=>$own,expected_revision=>4})->{data},'owner can edit own withdrawn draft');
$db->do(q{UPDATE assessment_questions SET prompt_en='Original',approved=0,revision=1 WHERE id IN (?,?)},undef,$unknown,$other);ok($p->execute($s[0],'administrator.update_question',{%u,question_id=>$unknown})->{data},'CEO edits unattributed draft');ok($p->execute($s[0],'administrator.set_question_approval',{question_id=>$other,expected_revision=>1,approved=>1})->{data},'CEO approves another administrator draft');
my $no_ceo=Academy::Portal->new(%opt,ceo_account_id=>undef);ok(!eval{$no_ceo->execute($s[0],'administrator.set_question_approval',{question_id=>$unknown,expected_revision=>2,approved=>1});1},'missing CEO binding does not authorize unattributed draft');
my ($audit_before)=$db->selectrow_array('SELECT COUNT(*) FROM academy_content_audit');
my ($revision_before)=$db->selectrow_array('SELECT COUNT(*) FROM academy_question_revision_audit');
ok(!eval{$p->execute($s[1],'administrator.update_question',{%u,question_id=>$unknown,expected_revision=>2});1},'cross-owner edit is denied even with the correct current revision');
ok(!eval{$p->execute($s[1],'administrator.set_question_approval',{question_id=>$unknown,expected_revision=>2,approved=>1});1},'cross-owner approval is denied even with the correct current revision');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_content_audit'),$audit_before,'denied approval produces no audit side effect');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_question_revision_audit'),$revision_before,'denied edit produces no audit side effect');
ok(!eval{$p->execute($s[2],'administrator.update_question',{%u,question_id=>$other,expected_revision=>1});1},'stale owner edit after CEO approval is denied');
$db->do(q{UPDATE academy_account_roles SET status='revoked' WHERE account_id=2 AND role='administrator'});
ok(!eval{$p->execute($s[1],'administrator.set_question_approval',{question_id=>$own,expected_revision=>5,approved=>1});1},'revoked administrator cannot modify questions');
done_testing;
