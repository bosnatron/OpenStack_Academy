use strict;
use warnings;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Cwd qw(getcwd);
use HTTP::Request::Common;
use HTTP::Cookies;
use Plack::Test;
use Plack::Util;
use JSON::PP ();
use DBI;
use Academy::Password qw(hash_password);
our ($fixture_dir,$database);
BEGIN {
    $fixture_dir=tempdir(CLEANUP=>1);$database="$fixture_dir/auth.sqlite";
    require Academy::Migrations;
    Academy::Migrations->apply(database_path=>$database,migration_dir=>'migrations');
    my $root=getcwd();open my $config,'>',"$fixture_dir/config.yml" or die $!;
    print $config <<"YAML";
appname: Web
appdir: '$root'
canonical_site_url: 'https://www.example.test'
log: error
layout: main
charset: UTF-8
template: template_toolkit
session: DBIC
academy_foundation:
  ceo_account_id: 4
  session_max_age: 600
  session_idle_timeout: 120
  login_account_max: 5
  login_source_max: 30
  login_window: 60
engines:
  template:
    template_toolkit:
      start_tag: '<%'
      end_tag: '%>'
  session:
    DBIC:
      db_connection_name: default
      is_http_only: 1
      cookie_same_site: Lax
plugins:
  DBIC:
    default:
      dsn: 'dbi:SQLite:dbname=$database'
      schema_class: Academy::Schema
      options:
        on_connect_do: ['PRAGMA foreign_keys = ON']
  Auth::Extensible:
    no_login_handler: 1
    no_default_pages: 1
    reset_password_handler: 0
    uri_base: 'https://www.example.test'
    realms:
      local:
        provider: DBIC
        schema_name: default
        users_resultset: LocalIdentity
        users_username_column: username
        users_password_column: password_hash
        users_password_check: check_password
YAML
    close $config;
    $ENV{DANCER_CONFDIR}=$fixture_dir;$ENV{PERLACADEMY_FOUNDATION_MODE}=1;$ENV{PERLACADEMY_LOCAL_AUTH_MODE}=1;
    $ENV{PERLACADEMY_CSRF_SECRET}='fictional-fixture-only-secret-0123456789';
    $ENV{PERLACADEMY_CSRF_SECURE}=0;$ENV{PERLACADEMY_RATE_SECRET}='fictional-rate-secret-for-testing-0123456789';
}
my $db=DBI->connect("dbi:SQLite:dbname=$database",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'learner','active'),(2,'learner','active')});
$db->do('INSERT INTO academy_learners(id) VALUES(1),(2)');
# Prior positive controls use explicitly approved fictional learners.
$db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES (1,'approved',1,1),(2,'approved',1,1)});
$db->do(q{INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(1,'fictional','learner@example.test',?)},undef,hash_password('fixture-password'));
$db->do('INSERT INTO academy_lessons(id,position,student_available) VALUES(1,1,1)');
$db->do('INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(2,1,0)');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(4,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(4,'administrator','active')});
$db->do(q{INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(4,'fictional-admin','admin@example.test',?)},undef,hash_password('fixture-admin-password'));
my $app=Plack::Util::load_psgi('bin/app.psgi');my $test=Plack::Test->create($app);my $jar=HTTP::Cookies->new;
sub send_req {my ($req)=@_;$jar->add_cookie_header($req);my $r=$test->request($req);$jar->extract_cookies($r);return $r}
my $page=send_req(GET 'http://localhost/');
is(send_req(GET 'http://localhost/academy/api/ceo-dashboard')->code,403,'anonymous visitor cannot reveal CEO navigation');
is(send_req(GET 'http://localhost/login/00000000000000000000000000000000')->code,404,'plugin default code-login page is disabled');
is(send_req(GET 'http://localhost/denied')->code,404,'plugin default denied page is disabled');
is(send_req(GET 'http://localhost/academy/sign-in')->code,302,'sign-in page remains behind the chess gate');
my ($token)=$page->content =~ /<meta name="csrf-token" content="([^"]+)"/;
ok($token,'real candidate page supplies a CSRF token');
my $pre=POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$token,Content=>[username=>'fictional',password=>'fixture-password'];
is(send_req($pre)->code,403,'local login is unavailable before the chess gate');
my $payload=JSON::PP::encode_json({puzzleId=>'queen-sacrifice-001',line=>[qw(a2c4 c3d2 c4c1 d2c1 c5b3)]});
my $chess=POST 'http://localhost/api/chess/unlock','Content-Type'=>'application/json','X-CSRF-Token'=>$token,Content=>$payload;
is(send_req($chess)->code,200,'real chess verification allows entry');
for my $path ('/Step01','/Step01/slackware','/Step01/debian') {
    my $blocked=send_req(GET "http://localhost$path");
    is($blocked->code,302,'first-lesson route requires sign-in after chess');
    like($blocked->header('Location') // '',qr!/academy/sign-in\z!,'first-lesson route redirects to sign-in');
}
my $signin_page=send_req(GET 'http://localhost/academy/sign-in');
is($signin_page->code,200,'chess-cleared visitor can open the sign-in page');
like($signin_page->content,qr/id="academy-login-form"/,'sign-in page has the local login form');
my ($session_before)=$db->selectrow_array('SELECT sessions_id FROM academy_dancer_sessions LIMIT 1');
my $without=POST 'http://localhost/academy/api/login',Content=>[username=>'fictional',password=>'fixture-password'];
is(send_req($without)->code,403,'login without CSRF token is rejected');
my $bad=POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$token,Content=>[username=>'fictional',password=>'wrong'];
my $bad_response=send_req($bad);
is($bad_response->code,401,'wrong password is rejected');
my $unknown_early=POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$token,Content=>[username=>'unknown-fixture',password=>'wrong'];
my $unknown_response=send_req($unknown_early);
is($unknown_response->code,401,'unknown account is rejected');
is($unknown_response->content,$bad_response->content,'unknown and incorrect credentials receive the same response');
my $login=POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$token,Content=>[username=>'fictional',password=>'fixture-password'];
my $signed=send_req($login);is($signed->code,200,'real DBIC provider authenticates the local learner');
my $first_lesson=send_req(GET 'http://localhost/Step01');
is($first_lesson->code,200,'signed-in learner can open the first lesson');
like($first_lesson->content,qr/id="academy-first-login-wisdom"/,'first learner login shows the wisdom message');
unlike(send_req(GET 'http://localhost/Step01')->content,qr/id="academy-first-login-wisdom"/,'a later page load does not repeat the message');
unlike(send_req(GET 'http://localhost/')->content,qr/id="academy-choice-(?:sign-in|register)"/,'signed-in learner sees no anonymous account controls');
unlike(send_req(GET 'http://localhost/')->content,qr!href="/academy/admin/preview/!,'learner does not receive CEO lesson links');
unlike(send_req(GET 'http://localhost/')->content,qr/id="ceo-dashboard-link"/,'learner never sees CEO dashboard navigation');
is(send_req(GET 'http://localhost/academy/api/ceo-dashboard')->code,403,'learner cannot reveal CEO navigation on static pages');
like(send_req(GET 'http://localhost/Step01')->content,qr/id="learner-attempts"/,'signed-in learner has a progress view');
my ($session_after)=$db->selectrow_array('SELECT sessions_id FROM academy_dancer_sessions LIMIT 1');
ok($session_before && $session_after && $session_before ne $session_after,'local login rotates the server-side session ID');
unlike($signed->content,qr/fixture-password|session|fictional/,'login response does not return credentials or session ID');
my $progress=send_req(GET 'http://localhost/academy/api/progress?learner_id=2');
is($progress->code,200,'registered local session can read learner progress');
is(JSON::PP::decode_json($progress->content)->{lessons}[0]{unlocked},1,'request identity does not select the other learner');
is(send_req(GET 'http://localhost/academy/assessment/1')->code,403,'unfinished assessment page is locked');
unlike(send_req(GET 'http://localhost/Step01')->content,qr!/academy/assessment/1!,'disabled assessment is not linked from lesson');
$db->do('UPDATE academy_lessons SET assessment_enabled=1 WHERE id=1');
my $assessment_entry=send_req(GET 'http://localhost/academy/assessment/1');
is($assessment_entry->code,200,'enabled assessment page is available to an authorized learner');
like($assessment_entry->content,qr/id="assessment-form"/,'assessment page contains the learner form');
unlike($assessment_entry->content,qr/correct_choice/,'assessment page does not expose answer keys');
like(send_req(GET 'http://localhost/Step01')->content,qr!/academy/assessment/1!,'enabled assessment is linked from lesson');
is(send_req(GET 'http://localhost/academy/assessment/1?class_id=bad')->code,403,'invalid class context is rejected');
$db->do('UPDATE academy_lessons SET assessment_enabled=0 WHERE id=1');
is(send_req(GET 'http://localhost/academy/assessment/1')->code,403,'withdrawn assessment page is locked again');
is(send_req(GET 'http://localhost/academy/professor')->code,403,'learner cannot open professor page');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'professor','active')});
$db->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(1,'verified',4,1)});
my $professor_page=send_req(GET 'http://localhost/academy/professor');
is($professor_page->code,200,'verified professor can open class page');
like($professor_page->content,qr/id="professor-create-class"/,'professor page includes class form');
like($professor_page->content,qr/id="professor-invite-form"/,'professor page includes invitation form');
like($professor_page->content,qr/id="professor-edit-form"/,'professor page includes class editing form');
like($professor_page->content,qr/id="professor-archive"/,'professor page includes class archival control');
like($professor_page->content,qr/id="professor-results"/,'professor page includes class results');
like(send_req(GET 'http://localhost/Step01')->content,qr/id="join-class-form"/,'learner lesson includes invitation redemption form');
like(send_req(GET 'http://localhost/')->content,qr!/academy/professor!,'verified professor sees class navigation');
unlike(send_req(GET 'http://localhost/')->content,qr/id="academy-choice-(?:sign-in|register)"/,'signed-in professor sees no anonymous account controls');
like($professor_page->header('Cache-Control') // '',qr/no-store/i,'professor page is not cached');
my @class_fields=(school=>'Fixture School',city=>'Mostar',grade=>'I-1',academic_year=>'2026/2027',language=>'bs',course=>'Linux',capacity=>24);
is(send_req(POST 'http://localhost/academy/api/classes/create',Content=>\@class_fields)->code,403,'real CSRF middleware rejects professor mutation without token');
my $create_class=POST 'http://localhost/academy/api/classes/create','X-CSRF-Token'=>$token,Content=>\@class_fields;
is(send_req($create_class)->code,200,'verified professor creates class through real CSRF middleware');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_classes WHERE professor_id=1'),1,'only the accepted professor request created a class');
$db->do(q{UPDATE academy_professor_verifications SET status='revoked' WHERE professor_id=1});
is(send_req(GET 'http://localhost/academy/professor')->code,403,'revoked professor cannot continue opening the page');
$db->do('UPDATE academy_local_identities SET password_hash=? WHERE account_id=1',undef,hash_password('replacement-fixture-password'));
is(send_req(GET 'http://localhost/academy/api/progress')->code,403,'password change invalidates the old session');
my $old=POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$token,Content=>[username=>'fictional',password=>'fixture-password'];
is(send_req($old)->code,401,'old password no longer signs in');
my $replacement=POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$token,Content=>[username=>'fictional',password=>'replacement-fixture-password'];
is(send_req($replacement)->code,200,'replacement password signs in');
my $direct=Plack::Test->create(Web->to_app);
my $bypass=POST 'http://localhost/academy/api/logout','X-CSRF-Token'=>$token,Content=>[];$jar->add_cookie_header($bypass);
is($direct->request($bypass)->code,403,'direct application call cannot bypass the CSRF wrapper');
my $no_logout=POST 'http://localhost/academy/api/logout',Content=>[];
is(send_req($no_logout)->code,403,'logout without a CSRF token is rejected');
my $logout=POST 'http://localhost/academy/api/logout','X-CSRF-Token'=>$token,Content=>[];
is(send_req($logout)->code,200,'valid logout revokes the session');
is(send_req(GET 'http://localhost/academy/api/progress')->code,403,'logged-out session cannot read progress');
is(send_req(GET 'http://localhost/Step01')->code,302,'logged-out learner is redirected to sign-in');
like(send_req(GET 'http://localhost/')->content,qr/id="lessons-title"/,'logging out preserves the current chess completion');
for (1..4) {
    my $unknown=POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$token,Content=>[username=>'unknown-fixture',password=>'wrong'];
    is(send_req($unknown)->code,401,'unknown account receives a generic login rejection');
}
my $limited=POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$token,Content=>[username=>'unknown-fixture',password=>'wrong'];
is(send_req($limited)->code,429,'configured account rate limit rejects the next request');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(3,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(3,'learner','active')});
$db->do('INSERT INTO academy_learners(id) VALUES(3)');
$db->do(q{INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(3,?,?,?)},undef,'učenik','unicode@example.test',hash_password('fixture-password'));
my $unicode_login=POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$token,'Content-Type'=>'application/x-www-form-urlencoded',Content=>'username=u%C4%8Denik&password=fixture-password';
is(send_req($unicode_login)->code,200,'UTF-8 username can authenticate through the real local provider');
is($db->selectrow_array('SELECT account_id FROM academy_authenticated_sessions WHERE revoked=0 ORDER BY rowid DESC LIMIT 1'),3,'UTF-8 login authenticates the intended account');
is(send_req(GET 'http://localhost/academy/admin/preview/assessment/1')->code,403,'signed-in learner cannot see administrator answer keys');
is(send_req(GET 'http://localhost/academy/api/admin/inventory/accounts')->code,403,'signed-in learner cannot inspect administrator inventory');
my ($prof_gen)=$db->selectrow_array('SELECT auth_generation FROM academy_accounts WHERE id=1');
is(send_req(POST 'http://localhost/academy/api/admin/professors/verify','X-CSRF-Token'=>$token,Content=>[professor_id=>1,expected_status=>'active',expected_generation=>$prof_gen,status=>'verified'])->code,403,'learner cannot approve a professor');
is(send_req(POST 'http://localhost/academy/api/admin/lessons/timing','X-CSRF-Token'=>$token,Content=>[lesson_id=>1,expected_revision=>1,expected_study_wait=>0,expected_answer_wait=>0,study_wait_seconds=>4,answer_wait_seconds=>2])->code,403,'learner cannot configure lesson timing');
is(send_req(POST 'http://localhost/academy/api/admin/accounts/active','X-CSRF-Token'=>$token,Content=>[target_id=>2,expected_active=>1,expected_generation=>0,active=>0])->code,403,'learner cannot suspend an account');
my ($assessment_version)=$db->selectrow_array('SELECT assessment_revision FROM academy_lessons WHERE id=1');
is(send_req(POST 'http://localhost/academy/api/admin/lessons/assessment','X-CSRF-Token'=>$token,Content=>[lesson_id=>1,expected_enabled=>0,expected_revision=>$assessment_version,enabled=>1])->code,403,'learner cannot activate assessment');
is(send_req(POST 'http://localhost/academy/api/admin/course/initialize','X-CSRF-Token'=>$token,Content=>[])->code,403,'learner cannot initialize course');
is(send_req(POST 'http://localhost/academy/api/admin/classes/active','X-CSRF-Token'=>$token,Content=>[class_id=>1,expected_active=>1,expected_revision=>1,active=>0])->code,403,'learner cannot use administrator class controls');
is(send_req(POST 'http://localhost/academy/api/admin/classes/update','X-CSRF-Token'=>$token,Content=>[class_id=>1,expected_revision=>1,school=>'School',city=>'City',grade=>'III-1',academic_year=>'2026/2027',language=>'bs',course=>'Linux',capacity=>24])->code,403,'learner cannot edit administrator class details');
my $admin_jar=HTTP::Cookies->new;
sub admin_req {my ($req)=@_;$admin_jar->add_cookie_header($req);my $r=$test->request($req);$admin_jar->extract_cookies($r);return $r}
my $admin_home=admin_req(GET 'http://localhost/');
my ($admin_token)=$admin_home->content =~ /<meta name="csrf-token" content="([^"]+)"/;
ok($admin_token,'administrator receives CSRF token without completing chess');
is(admin_req(GET 'http://localhost/academy/admin/preview/2')->code,403,'anonymous visitor cannot preview lessons');
is(admin_req(GET 'http://localhost/academy/admin/sign-in')->code,200,'explicit administrator sign-in is available without chess');
my $student_admin=POST 'http://localhost/academy/api/admin/login','X-CSRF-Token'=>$admin_token,Content=>[username=>'fictional',password=>'replacement-fixture-password'];
is(admin_req($student_admin)->code,401,'learner credentials cannot open the administrator path');
my $admin_login=POST 'http://localhost/academy/api/admin/login','X-CSRF-Token'=>$admin_token,Content=>[username=>'fictional-admin',password=>'fixture-admin-password'];
is(admin_req($admin_login)->code,200,'verified administrator signs in without chess');
my $progress_before=$db->selectrow_array('SELECT COUNT(*) FROM academy_progress');
my $attempts_before=$db->selectrow_array('SELECT COUNT(*) FROM assessment_attempts');
my $ceo_nav=admin_req(GET 'http://localhost/academy/api/ceo-dashboard');
is($ceo_nav->code,200,'active CEO session can reveal static-page navigation');
like($ceo_nav->header('Cache-Control') // '',qr/no-store/i,'CEO status response is not cached');
my $ceo_home=admin_req(GET 'http://localhost/');
is($ceo_home->code,200,'CEO opens homepage without chess');
like($ceo_home->header('Cache-Control') // '',qr/no-store/i,'CEO homepage is not stored in shared caches');
unlike($ceo_home->content,qr/id="academy-chess-gate"/,'CEO homepage bypasses chess without changing session gate');
unlike($ceo_home->content,qr/id="academy-choice-(?:sign-in|register)"/,'CEO sees no anonymous account controls');
like($ceo_home->content,qr/id="ceo-dashboard-link" href="\/academy\/admin"/,'CEO homepage shows dashboard navigation');
for my $position (1..11) {
    like($ceo_home->content,qr!href="/academy/admin/preview/$position"!,"CEO homepage links lesson $position");
    my $lesson_page=admin_req(GET "http://localhost/academy/admin/preview/$position");
    is($lesson_page->code,200,"CEO can open lesson $position without chess");
    like($lesson_page->content,qr/id="ceo-dashboard-link"/,"CEO lesson $position shows dashboard navigation");
}
my %direct_preview=(1=>1,2=>2,3=>3,4=>9,5=>10,6=>6,7=>7,8=>11,9=>8);
for my $step (1..9) {
    my $r=admin_req(GET sprintf('http://localhost/Step%02d',$step));
    is($r->code,302,"CEO direct lesson $step goes to protected preview");
    like($r->header('Location') // '',qr!/academy/admin/preview/$direct_preview{$step}\z!,"CEO direct lesson $step targets correct preview");
}
for my $distribution (qw(slackware debian)) {
    my $r=admin_req(GET "http://localhost/Step01/$distribution");
    like($r->header('Location') // '',qr!/academy/admin/preview/1/$distribution\z!,"CEO direct $distribution guide goes to protected preview");
    is(admin_req(GET "http://localhost/academy/admin/preview/1/$distribution")->code,200,"CEO reads $distribution guide");
}
is($db->selectrow_array('SELECT COUNT(*) FROM academy_progress'),$progress_before,'CEO homepage and lesson visits preserve learner progress');
is($db->selectrow_array('SELECT COUNT(*) FROM assessment_attempts'),$attempts_before,'CEO homepage and lesson visits preserve attempts');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(5,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(5,'administrator','active')});
$db->do(q{INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(5,'fictional-ordinary','ordinary@example.test',?)},undef,hash_password('fixture-ordinary-password'));
my $ordinary_jar=HTTP::Cookies->new;
sub ordinary_req {my ($req)=@_;$ordinary_jar->add_cookie_header($req);my $r=$test->request($req);$ordinary_jar->extract_cookies($r);return $r}
my $ordinary_start=ordinary_req(GET 'http://localhost/');my ($ordinary_token)=$ordinary_start->content =~ /<meta name="csrf-token" content="([^"]+)"/;
is(ordinary_req(POST 'http://localhost/academy/api/admin/login','X-CSRF-Token'=>$ordinary_token,Content=>[username=>'fictional-ordinary',password=>'fixture-ordinary-password'])->code,200,'ordinary administrator signs in');
is(ordinary_req(GET 'http://localhost/academy/admin/preview/2')->code,403,'ordinary administrator cannot use CEO lesson preview');
for my $server (qw(apache nginx)) {is(ordinary_req(GET "http://localhost/academy/admin/preview/9/$server")->code,403,"active ordinary administrator cannot preview $server");}
is(ordinary_req(GET 'http://localhost/academy/api/ceo-dashboard')->code,403,'ordinary administrator cannot reveal CEO navigation on static pages');
my $ordinary_home=ordinary_req(GET 'http://localhost/');like($ordinary_home->content,qr/id="academy-chess-gate"/,'ordinary administrator does not bypass chess');
is(ordinary_req(POST 'http://localhost/api/chess/unlock','Content-Type'=>'application/json','X-CSRF-Token'=>$ordinary_token,Content=>$payload)->code,200,'ordinary administrator may solve chess');
$ordinary_home=ordinary_req(GET 'http://localhost/');unlike($ordinary_home->content,qr/id="academy-choice-(?:sign-in|register)"/,'signed-in ordinary administrator sees no anonymous controls');
unlike($ordinary_home->content,qr!href="/academy/admin/preview/!,'ordinary administrator receives no CEO lesson links');
unlike($ordinary_home->content,qr/id="ceo-dashboard-link"/,'ordinary administrator sees no CEO dashboard link');
$db->do(q{UPDATE academy_account_roles SET status='revoked' WHERE account_id=5 AND role='administrator'});

is(admin_req(GET 'http://localhost/academy/admin')->code,200,'administrator can open the preview dashboard without chess');
like(admin_req(GET 'http://localhost/academy/admin')->content,qr/id="admin-inventory-table"/,'administrator dashboard contains an inventory table');
my $admin_content=admin_req(GET 'http://localhost/academy/admin')->content;
like($admin_content,qr/id="admin-question-form"/,'administrator dashboard contains draft question form');
for my $number (1..4) {
    like($admin_content,qr/name="choice${number}_bs"/,'question form contains Bosnian choice');
    like($admin_content,qr/name="choice${number}_en"/,'question form contains English choice');
}
is(admin_req(POST 'http://localhost/academy/api/admin/professors/verify',Content=>[professor_id=>1,expected_status=>'active',expected_generation=>$prof_gen,status=>'verified'])->code,403,'administrator mutation requires CSRF');
is(admin_req(POST 'http://localhost/academy/api/admin/professors/verify','X-CSRF-Token'=>$admin_token,Content=>[professor_id=>1,expected_status=>'active',expected_generation=>$prof_gen,status=>'verified',administrator_id=>3])->code,200,'administrator can verify a professor using the session identity');
is($db->selectrow_array(q{SELECT status FROM academy_professor_verifications WHERE professor_id=1}),'verified','verification records the approved status');
is($db->selectrow_array(q{SELECT actor_id FROM academy_admin_audit WHERE target_id=1 ORDER BY id DESC LIMIT 1}),4,'professor decision is audited to the actual administrator');
my ($admin_generation)=$db->selectrow_array('SELECT auth_generation FROM academy_accounts WHERE id=4');
my ($target_generation)=$db->selectrow_array('SELECT auth_generation FROM academy_accounts WHERE id=2');
is(admin_req(POST 'http://localhost/academy/api/admin/administrators/role','X-CSRF-Token'=>$admin_token,Content=>[target_id=>4,expected_status=>'active',expected_generation=>$admin_generation,status=>'revoked'])->code,403,'last administrator cannot revoke their own role');
isnt(admin_req(POST 'http://localhost/academy/api/admin/administrators/role',Content=>[target_id=>2,expected_status=>'none',expected_generation=>$target_generation,status=>'active'])->code,200,'administrator role change requires CSRF');
is(admin_req(POST 'http://localhost/academy/api/admin/administrators/role','X-CSRF-Token'=>$admin_token,Content=>[target_id=>2,expected_status=>'none',expected_generation=>$target_generation,status=>'active'])->code,200,'administrator can grant role to a verified account');
is(admin_req(POST 'http://localhost/academy/api/admin/administrators/role','X-CSRF-Token'=>$admin_token,Content=>[target_id=>2,expected_status=>'none',expected_generation=>$target_generation,status=>'revoked'])->code,403,'stale administrator role change is rejected');
is(admin_req(POST 'http://localhost/academy/api/admin/administrators/role','X-CSRF-Token'=>$admin_token,Content=>[target_id=>2,expected_status=>'active',expected_generation=>$target_generation+1,status=>'revoked'])->code,200,'administrator can revoke role');
my $inventory=admin_req(GET 'http://localhost/academy/api/admin/inventory/accounts');
is($inventory->code,200,'administrator can inspect inventory without chess');
ok(@{JSON::PP::decode_json($inventory->content)} >= 2,'administrator sees fictional accounts');
like($inventory->header('Cache-Control') // '',qr/no-store/i,'inventory is not cached');
is(lc($inventory->header('X-Content-Type-Options') // ''),'nosniff','inventory prevents content sniffing');
unlike($inventory->content,qr/fixture-password|password_hash/,'inventory excludes credentials');
is(admin_req(GET 'http://localhost/academy/api/admin/inventory/accounts?after=1%20OR%201=1')->code,400,'invalid cursor is rejected');
is(admin_req(GET 'http://localhost/academy/api/admin/inventory/nonsense')->code,400,'unknown inventory is rejected');
my ($admin_class_id)=$db->selectrow_array('SELECT id FROM academy_classes ORDER BY id LIMIT 1');
$db->do(q{INSERT INTO academy_invitations(class_id,token_digest,expires_at) VALUES(?,?,?)},undef,$admin_class_id,('f'x64),time+3600);
my $admin_invitation_id=$db->sqlite_last_insert_rowid;
isnt(admin_req(POST 'http://localhost/academy/api/admin/invitations/revoke',Content=>[class_id=>$admin_class_id,invitation_id=>$admin_invitation_id])->code,200,'administrator invitation control requires CSRF');
is(admin_req(POST 'http://localhost/academy/api/admin/invitations/revoke','X-CSRF-Token'=>$admin_token,Content=>[class_id=>$admin_class_id,invitation_id=>$admin_invitation_id])->code,200,'administrator can revoke an invitation');
my ($class_revision)=$db->selectrow_array('SELECT revision FROM academy_classes WHERE id=?',undef,$admin_class_id);
is(admin_req(POST 'http://localhost/academy/api/admin/classes/active','X-CSRF-Token'=>$admin_token,Content=>[class_id=>$admin_class_id,expected_active=>1,expected_revision=>$class_revision,active=>0])->code,200,'administrator can archive a class');
($class_revision)=$db->selectrow_array('SELECT revision FROM academy_classes WHERE id=?',undef,$admin_class_id);
is(admin_req(POST 'http://localhost/academy/api/admin/classes/active','X-CSRF-Token'=>$admin_token,Content=>[class_id=>$admin_class_id,expected_active=>0,expected_revision=>$class_revision,active=>1])->code,200,'administrator can restore a class');
($class_revision)=$db->selectrow_array('SELECT revision FROM academy_classes WHERE id=?',undef,$admin_class_id);
my ($class_owner)=$db->selectrow_array('SELECT professor_id FROM academy_classes WHERE id=?',undef,$admin_class_id);
my @class_edit=(class_id=>$admin_class_id,expected_revision=>$class_revision,school=>'Fictional school',city=>'Sarajevo',grade=>'III-1',academic_year=>'2026/2027',language=>'bs',course=>'Linux',capacity=>24);
is(admin_req(POST 'http://localhost/academy/api/admin/classes/update',Content=>\@class_edit)->code,403,'administrator class edit requires CSRF');
is(admin_req(POST 'http://localhost/academy/api/admin/classes/update','X-CSRF-Token'=>$admin_token,Content=>\@class_edit)->code,200,'administrator can edit fictional class');
is(admin_req(POST 'http://localhost/academy/api/admin/classes/update','X-CSRF-Token'=>$admin_token,Content=>\@class_edit)->code,403,'stale administrator class edit rejected');
is($db->selectrow_array('SELECT professor_id FROM academy_classes WHERE id=?',undef,$admin_class_id),$class_owner,'administrator class edit preserves owner');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_admin_class_edit_audit WHERE class_id=? AND actor_id=4',undef,$admin_class_id),1,'administrator class edit records session actor');
isnt(admin_req(POST 'http://localhost/academy/api/admin/course/initialize',Content=>[])->code,200,'course initialization requires CSRF');
is(admin_req(POST 'http://localhost/academy/api/admin/course/initialize','X-CSRF-Token'=>$admin_token,Content=>[])->code,403,'existing partial course is not overwritten');
isnt(admin_req(POST 'http://localhost/academy/api/admin/lessons/assessment',Content=>[lesson_id=>1,expected_enabled=>0,expected_revision=>$assessment_version,enabled=>1])->code,200,'assessment activation requires CSRF');
is(admin_req(POST 'http://localhost/academy/api/admin/lessons/assessment','X-CSRF-Token'=>$admin_token,Content=>[lesson_id=>1,expected_enabled=>0,expected_revision=>$assessment_version,enabled=>1])->code,403,'administrator cannot enable an incomplete first question bank');
isnt(admin_req(POST 'http://localhost/academy/api/admin/accounts/active',Content=>[target_id=>2,expected_active=>1,expected_generation=>$target_generation+2,active=>0])->code,200,'account state change requires CSRF');
is(admin_req(POST 'http://localhost/academy/api/admin/accounts/active','X-CSRF-Token'=>$admin_token,Content=>[target_id=>2,expected_active=>1,expected_generation=>$target_generation+2,active=>0])->code,200,'administrator can suspend a fictional account');
is($db->selectrow_array('SELECT active FROM academy_accounts WHERE id=2'),0,'fictional account is suspended');
is(admin_req(POST 'http://localhost/academy/api/admin/accounts/active','X-CSRF-Token'=>$admin_token,Content=>[target_id=>2,expected_active=>0,expected_generation=>$target_generation+3,active=>1])->code,200,'administrator can reactivate a fictional account');
is(admin_req(POST 'http://localhost/academy/api/admin/accounts/active','X-CSRF-Token'=>$admin_token,Content=>[target_id=>4,expected_active=>1,expected_generation=>$admin_generation,active=>0])->code,403,'last administrator cannot suspend their own account');
my @material_fields=(lesson_id=>1,kind=>'solution',title_bs=>'Fiktivno',title_en=>'Fictional',body_bs=>'Fiktivni sadrzaj',body_en=>'Content');
isnt(admin_req(POST 'http://localhost/academy/api/admin/materials/create',Content=>\@material_fields)->code,200,'material creation requires CSRF');
my $material_created=admin_req(POST 'http://localhost/academy/api/admin/materials/create','X-CSRF-Token'=>$admin_token,Content=>\@material_fields);
is($material_created->code,200,'administrator creates a material draft through the web route');
my $material_id=JSON::PP::decode_json($material_created->content);
my $material_detail=admin_req(GET "http://localhost/academy/api/admin/materials/$material_id");
is($material_detail->code,200,'administrator can read draft detail');
is(JSON::PP::decode_json($material_detail->content)->{status},'draft','web-created material is not published');
is(send_req(GET "http://localhost/academy/api/admin/materials/$material_id")->code,403,'learner cannot read draft detail');
isnt(admin_req(POST 'http://localhost/academy/api/admin/lessons/timing',Content=>[lesson_id=>1,expected_revision=>1,expected_study_wait=>0,expected_answer_wait=>0,study_wait_seconds=>4,answer_wait_seconds=>2])->code,200,'timing mutation requires CSRF');
is(admin_req(POST 'http://localhost/academy/api/admin/lessons/timing','X-CSRF-Token'=>$admin_token,Content=>[lesson_id=>1,expected_study_wait=>0,expected_answer_wait=>0,study_wait_seconds=>4,answer_wait_seconds=>2])->code,403,'timing mutation without the observed revision is rejected');
is(admin_req(POST 'http://localhost/academy/api/admin/lessons/timing','X-CSRF-Token'=>$admin_token,Content=>[lesson_id=>1,expected_revision=>1,expected_study_wait=>0,expected_answer_wait=>0,study_wait_seconds=>4,answer_wait_seconds=>2])->code,200,'administrator can set lesson timing through protected route');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_lesson_timing_audit WHERE actor_id=4 AND lesson_id=1'),1,'timing change records administrator audit');
is(admin_req(POST 'http://localhost/academy/api/admin/lessons/timing','X-CSRF-Token'=>$admin_token,Content=>[lesson_id=>1,expected_revision=>1,expected_study_wait=>0,expected_answer_wait=>0,study_wait_seconds=>9,answer_wait_seconds=>2])->code,403,'stale timing submission is rejected');
is(admin_req(GET 'http://localhost/academy/admin/preview/1')->code,200,'administrator previews first lesson without student progression');
is(admin_req(GET 'http://localhost/academy/admin/preview/1/slackware')->code,200,'administrator can preview the Slackware guide');
is(admin_req(GET 'http://localhost/academy/admin/preview/1/debian')->code,200,'administrator can preview the Debian guide');
is(admin_req(GET 'http://localhost/academy/admin/preview/2')->code,200,'administrator previews later lesson without unlocking it');
is(admin_req(GET 'http://localhost/academy/admin/preview/4')->code,200,'administrator can see the tmux guide');
is(admin_req(GET 'http://localhost/academy/admin/preview/5')->code,200,'administrator can see the Lynx guide');
my $server_choices=admin_req(GET 'http://localhost/academy/admin/preview/9');
like($server_choices->content,qr!href="/academy/admin/preview/9/apache"!,'server lesson links Apache');
like($server_choices->content,qr!href="/academy/admin/preview/9/nginx"!,'server lesson links NGINX');
for my $server (qw(apache nginx)) {
    my $guide=admin_req(GET "http://localhost/academy/admin/preview/9/$server");
    is($guide->code,200,"CEO can open $server guide");
    like($guide->content,qr/data-lesson-language="bs"/,"$server has Bosnian lesson content");
    like($guide->content,qr/data-lesson-language="en"/,"$server has English lesson content");
    is(send_req(GET "http://localhost/academy/admin/preview/9/$server")->code,403,"learner cannot open $server preview");
    is(ordinary_req(GET "http://localhost/academy/admin/preview/9/$server")->code,403,"ordinary administrator cannot open $server preview");
}
is(admin_req(GET 'http://localhost/academy/admin/preview/9/unknown')->code,404,'unknown server guide is rejected');
my $database_choices=admin_req(GET 'http://localhost/academy/admin/preview/10');
for my $database (qw(mariadb mysql)) {
    like($database_choices->content,qr!href="/academy/admin/preview/10/$database"!,"database lesson links $database");
    my $guide=admin_req(GET "http://localhost/academy/admin/preview/10/$database");
    is($guide->code,200,"CEO can open $database guide");
    like($guide->content,qr/data-lesson-language="bs"/,"$database has Bosnian content");
    like($guide->content,qr/data-lesson-language="en"/,"$database has English content");
    like($guide->content,qr!class="academy-nav-button lesson-previous" href="/academy/admin/preview/10"!,"$database returns to database choices");
    is(send_req(GET "http://localhost/academy/admin/preview/10/$database")->code,403,"learner cannot open $database preview");
    is(ordinary_req(GET "http://localhost/academy/admin/preview/10/$database")->code,403,"ordinary administrator cannot open $database preview");
    is($test->request(GET "http://localhost/academy/admin/preview/10/$database")->code,403,"anonymous visitor cannot open $database preview");
}
like($database_choices->content,qr!href="/academy/admin/preview/9"[^>]*rel="prev"!,'database choices retain previous lesson');
like($database_choices->content,qr!href="/academy/admin/preview/11"[^>]*rel="next"!,'database choices retain next lesson');
is(admin_req(GET 'http://localhost/academy/admin/preview/10/unknown')->code,404,'unknown database guide is rejected');
is(admin_req(GET 'http://localhost/academy/admin/preview/11')->code,200,'administrator can preview the last existing lesson');
my $q=$db->prepare(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(1,?,?,?,?,?,?,?,?,?,?,2,0)});
$q->execute('Fiktivno pitanje','Fictional question <script>fictional</script>','a','a','b','b','c','c','d','d');
my $assessment_page=admin_req(GET 'http://localhost/academy/admin/preview/assessment/1?language=en');
is($assessment_page->code,200,'administrator can open the assessment preview page');
like($assessment_page->content,qr/Fictional question/,'assessment preview includes the English question');
like($assessment_page->content,qr/&lt;script&gt;fictional&lt;\/script&gt;/,'assessment preview escapes question text');
unlike($assessment_page->content,qr/<script>fictional<\/script>/,'assessment preview does not render question text as HTML');
like($assessment_page->content,qr/data-lesson-language="bs"/,'Bosnian assessment text is available');
like($assessment_page->content,qr/data-lesson-language="en"/,'English assessment text is available');
my $assessment_preview=admin_req(GET 'http://localhost/academy/api/admin/preview/assessment/1?language=en');
is($assessment_preview->code,200,'administrator can preview assessment without an attempt');
is(JSON::PP::decode_json($assessment_preview->content)->[0]{correct_choice},2,'administrator can review the answer key');
my @question_fields=(lesson_id=>1,prompt_bs=>'Primjer',prompt_en=>'Example',choice1_bs=>'a',choice1_en=>'a',choice2_bs=>'b',choice2_en=>'b',choice3_bs=>'c',choice3_en=>'c',choice4_bs=>'d',choice4_en=>'d',correct_choice=>1);
my $created_question=admin_req(POST 'http://localhost/academy/api/admin/questions/create','X-CSRF-Token'=>$admin_token,Content=>\@question_fields);
is($created_question->code,200,'administrator can create a fictional draft question');
my $question_id=JSON::PP::decode_json($created_question->content);
is($db->selectrow_array('SELECT approved FROM assessment_questions WHERE id=?',undef,$question_id),0,'new question starts unapproved');
is(admin_req(POST 'http://localhost/academy/api/admin/questions/approval','X-CSRF-Token'=>$admin_token,Content=>[question_id=>$question_id,expected_revision=>1,approved=>1])->code,200,'administrator can approve a question');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_content_audit WHERE actor_id=4 AND question_id=?',undef,$question_id),2,'question creation and approval are audited');
is(admin_req(POST 'http://localhost/academy/api/admin/questions/approval','X-CSRF-Token'=>$admin_token,Content=>[question_id=>$question_id,expected_revision=>1,approved=>0])->code,403,'stale question approval is rejected');
isnt(admin_req(POST 'http://localhost/academy/api/admin/questions/update',Content=>[question_id=>$question_id,expected_revision=>2,@question_fields])->code,200,'question edit requires CSRF');
is(admin_req(POST 'http://localhost/academy/api/admin/questions/update','X-CSRF-Token'=>$admin_token,Content=>[question_id=>$question_id,expected_revision=>2,@question_fields])->code,200,'administrator can edit an exact question revision');
is($db->selectrow_array('SELECT approved FROM assessment_questions WHERE id=?',undef,$question_id),0,'edited question returns to draft');
is(send_req(POST 'http://localhost/academy/api/admin/questions/update','X-CSRF-Token'=>$token,Content=>[question_id=>$question_id,expected_revision=>3,@question_fields])->code,403,'learner cannot edit a question');
is(admin_req(GET 'http://localhost/academy/admin/preview/99')->code,404,'unknown lesson preview is unavailable');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_progress WHERE learner_id=4'),0,'administrator preview creates no student progress');
is($db->selectrow_array('SELECT COUNT(*) FROM assessment_attempts WHERE learner_id=4'),0,'administrator preview creates no assessment attempt');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_progress'),$progress_before,'administrator preview changes no learner progress');
is($db->selectrow_array('SELECT COUNT(*) FROM assessment_attempts'),$attempts_before,'administrator preview creates no learner attempts');
$db->do(q{UPDATE academy_account_roles SET status='revoked' WHERE account_id=4 AND role='administrator'});
is(admin_req(GET 'http://localhost/academy/admin')->code,403,'revoked administrator cannot continue previewing');
like(admin_req(GET 'http://localhost/')->content,qr/id="academy-chess-gate"/,'revoked CEO session loses homepage bypass immediately');
unlike(admin_req(GET 'http://localhost/')->content,qr/id="ceo-dashboard-link"/,'revoked CEO session loses dashboard navigation');
is(admin_req(GET 'http://localhost/academy/admin/preview/2')->code,403,'revoked CEO session cannot open lesson preview');
is(admin_req(GET 'http://localhost/academy/api/ceo-dashboard')->code,403,'revoked CEO session loses static-page navigation');
is(admin_req(GET 'http://localhost/Step01')->code,302,'revoked CEO session cannot open lesson directly');
is(admin_req(GET 'http://localhost/academy/api/admin/inventory/accounts')->code,403,'revoked administrator cannot inspect inventory');
{
    local $ENV{PERLACADEMY_RATE_SECRET};delete $ENV{PERLACADEMY_RATE_SECRET};
    open my $child,'-|',$^X,'-Ilib','-e','use Web;print q{unexpected success}' or die $!;
    local $/;my $output=<$child> // '';close $child;
    ok(($? >> 8)!=0 && $output !~ /unexpected success/,'local-auth startup fails without the rate-limit secret');
}
{
    open my $original,'<',"$fixture_dir/config.yml" or die $!;my $source;{local $/;$source=<$original>}close $original;
    my @cases=(
      ['default-pages',sub {$_[0] =~ s/no_default_pages: 1/no_default_pages: 0/}],
      ['default-reset',sub {$_[0] =~ s/reset_password_handler: 0/reset_password_handler: 1/}],
      ['untrusted-base',sub {$_[0] =~ s!uri_base: 'https://www.example.test'!uri_base: 'https://other.example.test'!}],
    );
    for my $case (@cases) {
        my ($name,$change)=@$case;my $dir="$fixture_dir/$name";mkdir $dir or die $!;my $copy=$source;$change->($copy);
        open my $out,'>',"$dir/config.yml" or die $!;print $out $copy;close $out;
        local $ENV{DANCER_CONFDIR}=$dir;
        open my $child,'-|',$^X,'-Ilib','-e','use Web; print "unexpected success"' or die $!;
        my $output;{local $/;$output=<$child> // ''}close $child;my $exit=$? >> 8;
        ok($exit!=0,"startup rejects $name configuration");unlike($output,qr/unexpected success/,"$name never starts serving");
    }
}
$db->disconnect;
done_testing;
