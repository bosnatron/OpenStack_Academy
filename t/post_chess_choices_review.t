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
unlike($page->content,qr!href="/academy/admin/sign-in"!,'public homepage has no administrator sign-in link before chess');
is(send_req(GET 'http://localhost/academy/admin')->code,403,'anonymous visitor cannot open the administrator dashboard');
is(send_req(GET 'http://localhost/academy/admin/sign-in')->code,200,'direct administrator sign-in remains available');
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
my $after_chess=send_req(GET 'http://localhost/');
like($after_chess->content,qr/id="academy-choice-sign-in"/,'post-chess sign-in is visible');
like($after_chess->content,qr/id="academy-choice-register"/,'post-chess registration choice is visible');
unlike($after_chess->content,qr/id="academy-choice-admin"/,'post-chess administrator button is absent');
unlike($after_chess->content,qr!href="/academy/admin/sign-in"!,'post-chess public homepage has no administrator sign-in link');
unlike($after_chess->content,qr!<a href="/Step01">!,'unadmitted learner sees a locked first lesson');
my $learner_signin=send_req(GET 'http://localhost/academy/sign-in');
is($learner_signin->code,200,'learner sign-in is available after chess');
unlike($learner_signin->content,qr!href="/academy/admin/sign-in"!,'learner sign-in page has no administrator sign-in link');
like($learner_signin->content,qr/id="academy-login-form"/,'learner sign-in form remains available');

done_testing;
