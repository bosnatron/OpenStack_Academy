use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::SessionRegistry;
use Academy::Portal;

my $dir=tempdir(CLEANUP=>1);my $path="$dir/portal.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1),(3,1),(4,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES
 (1,'learner','active'),(2,'learner','active'),(3,'professor','active'),(4,'administrator','active')});
$db->do('INSERT INTO academy_learners(id) VALUES(1),(2)');
# Prior positive controls use explicitly approved fictional learners.
$db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES (1,'approved',1,1),(2,'approved',1,1)});
$db->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(3,'verified',4,1)});
$db->do('INSERT INTO academy_lessons(id,position,student_available) VALUES(1,1,1)');
$db->do('INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(1,1,1),(2,1,1)');
my $now=1000;my %opts=(dbh=>$db,max_age=>600,idle_timeout=>120,clock=>sub{$now});
my $registry=Academy::SessionRegistry->new(%opts);my $portal=Academy::Portal->new(%opts);
my @ids=map {"fictional-portal-session-00$_"} 1..4;
for my $id (1..4) {$registry->register(session_id=>$ids[$id-1],context=>{account_id=>$id,generation=>0,issued_at=>900,last_seen=>950})}
sub denied (&$) {my ($work,$message)=@_;my $ok=eval {$work->();1};ok(!$ok,$message)}
my $class=$portal->execute($ids[2],'professor.create_class',{school=>'Example School',city=>'Mostar',grade=>'I-1',academic_year=>'2026/2027',language=>'bs',course=>'Linux',capacity=>20})->{data};
ok($class,'verified professor can create a class through a registered session');
is_deeply([map {$_->{id}} @{$portal->execute($ids[2],'professor.list_classes',{})->{data}}],[$class],'registered professor can list own class');
my $overview=$portal->execute($ids[0],'learner.overview',{})->{data};
is($overview->{lessons}[0]{unlocked},1,'registered learner can read own progress');
denied {$portal->execute($ids[0],'professor.list_classes',{})} 'learner cannot use professor operations';
denied {$portal->execute($ids[0],'learner.overview',{learner_id=>2})} 'request cannot select a different learner';
denied {$portal->execute($ids[0],'learner.overview',{session=>{account_id=>2}})} 'request cannot supply session context';
denied {$portal->execute($ids[0],'learner.overview',{session_id=>$ids[1]})} 'request cannot replace server session identity';
denied {$portal->execute($ids[0],'registry.revoke',{})} 'unlisted internal methods are unavailable';
denied {$portal->execute('fictional-unregistered-session','learner.overview',{})} 'unknown session is unavailable';
ok($registry->revoke(session_id=>$ids[0]),'session is revoked');
denied {$portal->execute($ids[0],'learner.overview',{})} 'revoked session cannot read overview';
ok($portal->execute($ids[1],'learner.overview',{}),'another learner session remains usable');
$now=1120;
denied {$portal->execute($ids[2],'professor.list_classes',{})} 'expired session cannot list classes';
$db->disconnect;
done_testing;
