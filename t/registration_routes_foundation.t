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
our ($fixture_dir,$database);
BEGIN {
    $fixture_dir=tempdir(CLEANUP=>1);$database="$fixture_dir/registration.sqlite";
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
YAML
    close $config;
    $ENV{DANCER_CONFDIR}=$fixture_dir;$ENV{PERLACADEMY_FOUNDATION_MODE}=1;
    $ENV{PERLACADEMY_CSRF_SECRET}='fictional-fixture-only-secret-0123456789';$ENV{PERLACADEMY_CSRF_SECURE}=0;
}
use Academy::RegistrationRoutes;
use Academy::RegistrationFlow;
use Academy::RateLimit;
{
    package FictionalRouteDelivery;
    sub new {bless {messages=>[],fail=>0},shift}
    sub send_challenge {my ($self,%args)=@_;push @{$self->{messages}},\%args;die 'fictional delivery unavailable' if $self->{fail};return 1}
}
my $db=DBI->connect("dbi:SQLite:dbname=$database",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
my $delivery=FictionalRouteDelivery->new;my @failures;
my $flow=Academy::RegistrationFlow->new(dbh=>$db,delivery=>$delivery,code_ttl=>300,on_delivery_failure=>sub {push @failures,[@_]});
my $rate=Academy::RateLimit->new(dbh=>$db,secret=>'fictional-rate-secret-for-testing-0123456789');
my $app=Plack::Util::load_psgi('bin/app.psgi');
my $other=DBI->connect("dbi:SQLite:dbname=$fixture_dir/other.sqlite",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$other->do('PRAGMA foreign_keys=ON');
my $other_rate=Academy::RateLimit->new(dbh=>$other,secret=>'fictional-rate-secret-for-testing-0123456789');
ok(!eval {Academy::RegistrationRoutes->install(flow=>$flow,rate=>$other_rate,policy=>{account_max=>3,source_max=>100,window=>60});1},'registration rejects a mismatched rate-limit database');
my $other_flow=Academy::RegistrationFlow->new(dbh=>$other,delivery=>$delivery,code_ttl=>300,on_delivery_failure=>sub {});
ok(!eval {Academy::RegistrationRoutes->install(flow=>$other_flow,rate=>$rate,policy=>{account_max=>3,source_max=>100,window=>60});1},'registration rejects a mismatched identity database');
$other->disconnect;
Academy::RegistrationRoutes->install(flow=>$flow,rate=>$rate,policy=>{account_max=>3,source_max=>100,window=>60});
my $test=Plack::Test->create($app);my $jar=HTTP::Cookies->new;
sub send_req {my ($req)=@_;$jar->add_cookie_header($req);my $r=$test->request($req);$jar->extract_cookies($r);return $r}
my $page=send_req(GET 'http://localhost/');
is(send_req(GET 'http://localhost/academy/register')->code,302,'registration page requires the chess gate');
my ($token)=$page->content =~ /<meta name="csrf-token" content="([^"]+)"/;
ok($token,'registration fixture receives a CSRF token');
my $pre=POST 'http://localhost/academy/api/register','X-CSRF-Token'=>$token,Content=>[username=>'fictional',email=>'fictional@example.test'];
is(send_req($pre)->code,403,'registration requires the chess gate');
my $payload=JSON::PP::encode_json({puzzleId=>'queen-sacrifice-001',line=>[qw(a2c4 c3d2 c4c1 d2c1 c5b3)]});
is(send_req(POST 'http://localhost/api/chess/unlock','Content-Type'=>'application/json','X-CSRF-Token'=>$token,Content=>$payload)->code,200,'fictional browser completes chess');
my $registration_page=send_req(GET 'http://localhost/academy/register');
is($registration_page->code,200,'registration page is available when fixture delivery is installed');
like($registration_page->content,qr!action="/academy/api/register"!,'registration page posts to registration route');
like($registration_page->content,qr/name="username"/,'registration page requests a username');
my $recovery_page=send_req(GET 'http://localhost/academy/recover');
like($recovery_page->content,qr!action="/academy/api/password-reset"!,'recovery page posts to reset route');
unlike($recovery_page->content,qr/name="username"/,'recovery page does not request a username');
my $verification_page=send_req(GET 'http://localhost/academy/verify');
like($verification_page->content,qr!action="/academy/api/password-confirm"!,'verification page posts to confirmation route');
like($verification_page->content,qr/type="password"/,'verification page keeps password entry masked');
like($verification_page->header('Cache-Control') // '',qr/no-store/i,'verification page is not cached');
my $missing=POST 'http://localhost/academy/api/register',Content=>[username=>'fictional',email=>'fictional@example.test'];
is(send_req($missing)->code,403,'registration requires CSRF protection');
my $register=POST 'http://localhost/academy/api/register','X-CSRF-Token'=>$token,Content=>[username=>'fictional',email=>'fictional@example.test',language=>'bs'];
my $registered=send_req($register);is($registered->code,202,'registration sends a generic accepted response');
my $code=$delivery->{messages}[-1]{token};
ok($code && index($registered->content,$code)<0,'verification code is available only to fictional delivery');
my $conflict=POST 'http://localhost/academy/api/register','X-CSRF-Token'=>$token,Content=>[username=>'other',email=>'fictional@example.test'];
my $conflict_response=send_req($conflict);
is($conflict_response->code,202,'conflicting registration receives generic response');
is($conflict_response->content,$registered->content,'conflicting and new registration responses match');
is(scalar @{$delivery->{messages}},1,'conflicting request sends no code');
my $wrong=POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$token,Content=>[code=>('f' x 64),password=>'fictional-password'];
is(send_req($wrong)->code,400,'wrong verification code is rejected');
my $common=join('',('password') x 2);
is(send_req(POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$token,Content=>[code=>$code,password=>$common])->code,400,'registration rejects a local common-password match');
my $confirm=POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$token,Content=>[code=>$code,password=>'fictional-password'];
is(send_req($confirm)->code,200,'delivered verification code permits password creation');
is(send_req($confirm)->code,400,'verification code cannot be reused');
my $unknown=POST 'http://localhost/academy/api/password-reset','X-CSRF-Token'=>$token,Content=>[email=>'unknown@example.test',language=>'en'];
my $unknown_response=send_req($unknown);
my $known=POST 'http://localhost/academy/api/password-reset','X-CSRF-Token'=>$token,Content=>[email=>'fictional@example.test',language=>'en'];
my $known_response=send_req($known);
is($unknown_response->code,202,'unknown recovery email receives generic response');
is($known_response->content,$unknown_response->content,'known and unknown recovery responses match');
is($delivery->{messages}[-1]{purpose},'reset_password','eligible account receives fictional reset delivery');
my $reset_code=$delivery->{messages}[-1]{token};
is(send_req(POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$token,Content=>[code=>$reset_code,password=>$common])->code,400,'recovery rejects a local common-password match');
is(send_req(POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$token,Content=>[code=>$reset_code,password=>'replacement-password'])->code,200,'recovery code sets a replacement password');
$delivery->{fail}=1;
my $failed=POST 'http://localhost/academy/api/register','X-CSRF-Token'=>$token,Content=>[username=>'retry',email=>'retry@example.test'];
is(send_req($failed)->code,202,'delivery failure remains a generic response');
is_deeply($failures[-1],['create_password'],'delivery failure is reported without code or contact');
my $old=$delivery->{messages}[-1]{token};$delivery->{fail}=0;
is(send_req($failed)->code,202,'failed delivery can be retried');
my $latest=$delivery->{messages}[-1]{token};isnt($latest,$old,'retry issues a replacement code');
is(send_req(POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$token,Content=>[code=>$old,password=>'fictional-password'])->code,400,'old code is invalid after retry');
is(send_req(POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$token,Content=>[code=>$latest,password=>'fictional-password'])->code,200,'replacement code can verify the account');
is(send_req($register)->code,202,'existing verified registration remains generic');
is(send_req($register)->code,429,'configured registration account limit rejects the next request');
is(send_req(POST 'http://localhost/academy/api/register','X-CSRF-Token'=>$token,Content=>[username=>'bad',email=>'not-an-email'])->code,400,'invalid registration input is rejected');
my $unicode_request=POST 'http://localhost/academy/api/register','X-CSRF-Token'=>$token,'Content-Type'=>'application/x-www-form-urlencoded',Content=>'username=u%C4%8Denik&email=unicode%40example.test&language=bs';
is(send_req($unicode_request)->code,202,'registration accepts a UTF-8 Bosnian username');
is($db->selectrow_array('SELECT username FROM academy_local_identities WHERE contact_email=?',undef,'unicode@example.test'),'učenik','UTF-8 username is stored without corruption');
my $direct=Plack::Test->create(Web->to_app);my $bypass=POST 'http://localhost/academy/api/password-reset','X-CSRF-Token'=>$token,Content=>[email=>'fictional@example.test'];$jar->add_cookie_header($bypass);
is($direct->request($bypass)->code,403,'direct application call cannot bypass CSRF middleware');
$db->disconnect;
done_testing;
