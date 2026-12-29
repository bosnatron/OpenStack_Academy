use strict;
use warnings;
use Test::More;
use Config;
use File::Temp qw(tempdir);
use Cwd qw(getcwd);
use HTTP::Request::Common;
use HTTP::Cookies;
use Plack::Test;
use Plack::Util;
use JSON::PP ();
use DBI;
use lib 't/fixtures';
use AcademyTestSMTP;
use Academy::Migrations;
my ($openssl)=grep {-f $_ && -x $_} map {"$_/openssl"} split /:/,($ENV{PATH} // '');
plan skip_all=>'local SMTP TLS fixture requires fork and openssl' unless $Config{d_fork} && $openssl;
my $dir=tempdir(CLEANUP=>1);my $database="$dir/site.sqlite";my $root=getcwd();
Academy::Migrations->apply(database_path=>$database,migration_dir=>'migrations');
my ($key,$cert)=AcademyTestSMTP::certificate($dir,$openssl,'localhost','localhost');
sub configuration {
    my ($port,$security)=@_;
    return <<"YAML";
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
  registration:
    code_ttl: 300
    limits:
      account_max: 5
      source_max: 30
      window: 60
    smtp:
      from: sender\@example.test
      host: localhost
      port: $port
      security: $security
      ca_file: '$cert'
      timeout: 5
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
}
$ENV{DANCER_CONFDIR}=$dir;$ENV{PERLACADEMY_FOUNDATION_MODE}=1;$ENV{PERLACADEMY_LOCAL_AUTH_MODE}=1;$ENV{PERLACADEMY_REGISTRATION_MODE}=1;
$ENV{PERLACADEMY_CSRF_SECRET}='fictional-fixture-only-secret-0123456789';$ENV{PERLACADEMY_CSRF_SECURE}=0;
$ENV{PERLACADEMY_RATE_SECRET}='fictional-rate-secret-for-testing-0123456789';
$ENV{PERLACADEMY_SMTP_USERNAME}='fictional-user';$ENV{PERLACADEMY_SMTP_PASSWORD}='fictional-password';
sub write_config {open my $f,'>',"$dir/config.yml" or die $!;print {$f} $_[0];close $f}
write_config(configuration(12345,'ssl'));
{
    local $ENV{PERLACADEMY_SMTP_PASSWORD};delete $ENV{PERLACADEMY_SMTP_PASSWORD};
    open my $child,'-|',$^X,'-Ilib','-e','use Web; print "unexpected success"' or die $!;
    my $out;{local $/;$out=<$child> // ''}close $child;ok(($? >> 8)!=0 && $out !~ /unexpected success/,'registration startup fails closed without SMTP credentials');
}
write_config(configuration(12345,'maybestarttls'));
{
    open my $child,'-|',$^X,'-Ilib','-e','use Web; print "unexpected success"' or die $!;
    my $out;{local $/;$out=<$child> // ''}close $child;ok(($? >> 8)!=0 && $out !~ /unexpected success/,'registration startup rejects opportunistic TLS');
}
my ($port,$pid,$read)=AcademyTestSMTP::fixture_server(tls=>1,key=>$key,cert=>$cert,auth_ok=>1,capture_code=>1);
write_config(configuration($port,'ssl'));
my $db=DBI->connect("dbi:SQLite:dbname=$database",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_lessons(id,position,student_available) VALUES(1,1,1)');
my $app=Plack::Util::load_psgi('bin/app.psgi');my $test=Plack::Test->create($app);my $jar=HTTP::Cookies->new;
sub send_req {my ($req)=@_;$jar->add_cookie_header($req);my $response=$test->request($req);$jar->extract_cookies($response);return $response}
my $home=send_req(GET 'http://localhost/');my ($csrf)=$home->content =~ /<meta name="csrf-token" content="([^"]+)"/;ok($csrf,'fixture receives CSRF token');
my $chess=JSON::PP::encode_json({puzzleId=>'queen-sacrifice-001',line=>[qw(a2c4 c3d2 c4c1 d2c1 c5b3)]});
is(send_req(POST 'http://localhost/api/chess/unlock','X-CSRF-Token'=>$csrf,'Content-Type'=>'application/json',Content=>$chess)->code,200,'fictional learner completes chess');
like(send_req(GET 'http://localhost/')->content,qr!id="academy-choice-register"[^>]*href="/academy/register"!,'post-chess registration links to the configured local registration service');
like(send_req(GET 'http://localhost/academy/sign-in')->content,qr!href="/academy/register"!,'configured registration appears on sign-in page');
my $res=send_req(POST 'http://localhost/academy/api/register','X-CSRF-Token'=>$csrf,Content=>[username=>'fictional-new',email=>'receiver@example.test',language=>'en']);
is($res->code,202,'registration request receives generic accepted response');
my $received;{local $/;$received=<$read> // ''}close $read;waitpid($pid,0);
my ($code)=$received =~ /\Aaccepted-code:([0-9a-f]{64})\z/;
ok(defined($code),'local fictional TLS receiver obtained a one-time code');
BAIL_OUT('fictional SMTP did not deliver a verification code') unless defined $code;
ok(index($res->content,$code)<0,'registration response does not expose the code');
is(send_req(POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$csrf,Content=>[code=>$code,password=>'fictional-new-password'])->code,200,'one-time code sets the password');
is(send_req(POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$csrf,Content=>[code=>$code,password=>'fictional-new-password'])->code,400,'code cannot be reused');
is(send_req(POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$csrf,Content=>[username=>'fictional-new',password=>'fictional-new-password'])->code,200,'verified fictional learner can sign in');
is(send_req(GET 'http://localhost/Step01')->code,302,'verified identity alone waits for admission');
my ($fixture_account)=$db->selectrow_array(q{SELECT account_id FROM academy_local_identities WHERE username='fictional-new'});
$db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES(?,'approved',1,?)},undef,$fixture_account,$fixture_account);
is(send_req(GET 'http://localhost/Step01')->code,200,'verified fictional learner can open the first lesson');
is(send_req(GET 'http://localhost/Step02')->code,302,'later lesson stays locked');
my ($reset_port,$reset_pid,$reset_read)=AcademyTestSMTP::fixture_server(port=>$port,tls=>1,key=>$key,cert=>$cert,auth_ok=>1,capture_code=>1);
is($reset_port,$port,'fictional receiver restarts on the same local endpoint for recovery');
my $reset_response=send_req(POST 'http://localhost/academy/api/password-reset','X-CSRF-Token'=>$csrf,Content=>[email=>'receiver@example.test',language=>'en']);
is($reset_response->code,202,'password recovery returns a generic response');
my $reset_received;{local $/;$reset_received=<$reset_read> // ''}close $reset_read;waitpid($reset_pid,0);
my ($reset_code)=$reset_received =~ /\Aaccepted-code:([0-9a-f]{64})\z/;
ok(defined($reset_code),'fictional TLS receiver obtained a recovery code');
BAIL_OUT('fictional SMTP did not deliver a recovery code') unless defined $reset_code;
ok(index($reset_response->content,$reset_code)<0,'recovery response does not expose the code');
is(send_req(POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$csrf,Content=>[code=>$reset_code,password=>'fictional-reset-password'])->code,200,'one-time recovery code sets a replacement password');
is(send_req(GET 'http://localhost/academy/api/progress')->code,403,'password reset invalidates the earlier session');
is(send_req(POST 'http://localhost/academy/api/password-confirm','X-CSRF-Token'=>$csrf,Content=>[code=>$reset_code,password=>'fictional-reset-password'])->code,400,'recovery code cannot be reused');
is(send_req(POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$csrf,Content=>[username=>'fictional-new',password=>'fictional-new-password'])->code,401,'old password no longer signs in');
is(send_req(POST 'http://localhost/academy/api/login','X-CSRF-Token'=>$csrf,Content=>[username=>'fictional-new',password=>'fictional-reset-password'])->code,200,'replacement password signs in');
$db->disconnect;done_testing;
