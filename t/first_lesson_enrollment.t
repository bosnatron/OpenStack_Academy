use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use OIDC::Client::Identity;
use Academy::Migrations;
use Academy::Verification;
use Academy::ExternalIdentity;
use Academy::Assessment;
use Academy::Learner;

my $dir=tempdir(CLEANUP=>1);my $path="$dir/enrollment.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
my $v=Academy::Verification->new(dbh=>$db);
my $pending=$v->register_learner(username=>'fictional',contact_email=>'first@example.test',expires_at=>time+300);
$v->consume_and_set_password(token=>$pending->{verification_token},new_password=>'fictional-password');
my $issuer='https://identity.example.test';
my $external=Academy::ExternalIdentity->new(dbh=>$db,issuer=>$issuer,clock=>sub{1000});
my $identity=OIDC::Client::Identity->new(subject=>'subject',claims=>{iss=>$issuer,sub=>'subject',exp=>1200},token=>'fictional-token',expires_at=>1200);
my $oidc=$external->authenticate(identity=>$identity);
# Both independent learner fixtures receive explicit approval before positive controls.
for my $id ($pending->{account_id},$oidc->{account_id}) { ok(!eval { Academy::Assessment->new(dbh=>$db)->ensure_initial_progress(learner_id=>$id); 1 },'unapproved identity cannot begin'); $db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES(?,'approved',1,?)},undef,$id,$id); }
$db->do('INSERT INTO academy_lessons(id,position,student_available) VALUES(1,1,1),(2,2,1)');
my $assessment=Academy::Assessment->new(dbh=>$db);
my $learner_api=Academy::Learner->new(dbh=>$db,max_age=>600,idle_timeout=>120,clock=>sub{1000});
my $generation=$db->selectrow_array('SELECT auth_generation FROM academy_accounts WHERE id=?',undef,$pending->{account_id});
my $learner_session={account_id=>$pending->{account_id},generation=>$generation,issued_at=>900,last_seen=>950};
my $overview=$learner_api->overview(session=>$learner_session)->{data};
is($overview->{lessons}[0]{unlocked},1,'overview shows the available first lesson to a new learner');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_progress WHERE learner_id=?',undef,$pending->{account_id}),0,'reading the overview does not modify progress');
for my $case (['local',$pending->{account_id}],['OIDC',$oidc->{account_id}]) {
    my ($label,$id)=@$case;
    ok(eval {$assessment->begin_study(learner_id=>$id,lesson_id=>1);1},"$label learner can begin the first available lesson after approval") or diag($@);
    ok(!eval {$assessment->begin_study(learner_id=>$id,lesson_id=>2);1},"$label learner cannot begin the next lesson without unlock");
}
$db->do('UPDATE academy_progress SET unlocked=0 WHERE learner_id=? AND lesson_id=1',undef,$pending->{account_id});
ok(!eval {$assessment->begin_study(learner_id=>$pending->{account_id},lesson_id=>1);1},'an existing explicit first-lesson lock is not overwritten');
is($db->selectrow_array('SELECT unlocked FROM academy_progress WHERE learner_id=? AND lesson_id=1',undef,$pending->{account_id}),0,'existing progress remains unchanged');
$db->do('DELETE FROM academy_progress WHERE learner_id=?',undef,$oidc->{account_id});
$db->do('UPDATE academy_lessons SET student_available=0 WHERE id=1');
ok(!eval {$assessment->begin_study(learner_id=>$oidc->{account_id},lesson_id=>1);1},'an unavailable first lesson is not opened');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_progress WHERE learner_id=?',undef,$oidc->{account_id}),0,'unavailable lesson creates no progress record');
$db->do('UPDATE academy_lessons SET student_available=1 WHERE id=1');
$db->do('UPDATE academy_accounts SET active=0 WHERE id=?',undef,$oidc->{account_id});
ok(!eval {$assessment->begin_study(learner_id=>$oidc->{account_id},lesson_id=>1);1},'disabled learner cannot create initial progress');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_progress WHERE learner_id=?',undef,$oidc->{account_id}),0,'disabled account has no new progress');
$db->disconnect;
done_testing;
