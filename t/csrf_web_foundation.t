use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use Cwd qw(getcwd);
use HTTP::Request::Common;
use HTTP::Cookies;
use Plack::Test;
use Plack::Util;
use JSON::PP ();
our ($fixture_dir,$database);
BEGIN {
    $fixture_dir=tempdir(CLEANUP=>1);$database="$fixture_dir/website.sqlite";
    require Academy::Migrations;
    Academy::Migrations->apply(database_path=>$database,migration_dir=>'migrations');
    my $root=getcwd();open my $config,'>',"$fixture_dir/config.yml" or die $!;
    print $config <<"YAML";
appname: Web
appdir: '$root'
canonical_site_url: 'https://www.example.test'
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
    $ENV{PERLACADEMY_CSRF_SECRET}='fictional-fixture-only-secret-0123456789';
    $ENV{PERLACADEMY_CSRF_SECURE}=0;
}
my $app=Plack::Util::load_psgi('bin/app.psgi');my $test=Plack::Test->create($app);
my $jar=HTTP::Cookies->new;
my $page=$test->request(GET 'http://localhost/');$jar->extract_cookies($page);
is($page->code,200,'foundation website opens on local loopback');
my ($token)=$page->content =~ /<meta name="csrf-token" content="([^"]+)"/;
ok($token,'website supplies CSRF token to the existing page');
my $payload=JSON::PP::encode_json({puzzleId=>'queen-sacrifice-001',line=>[qw(a2c4 c3d2 c4c1 d2c1 c5b3)]});
my $without=POST 'http://localhost/api/chess/unlock','Content-Type'=>'application/json',Content=>$payload;
$jar->add_cookie_header($without);is($test->request($without)->code,403,'chess POST without CSRF token is rejected');
my $invalid=POST 'http://localhost/api/chess/unlock','Content-Type'=>'application/json','X-CSRF-Token'=>$token,Content=>'{}';
$jar->add_cookie_header($invalid);is($test->request($invalid)->code,400,'valid CSRF token does not bypass the chess solution');
my $valid=POST 'http://localhost/api/chess/unlock','Content-Type'=>'application/json','X-CSRF-Token'=>$token,Content=>$payload;
$jar->add_cookie_header($valid);my $result=$test->request($valid);$jar->extract_cookies($result);
is($result->code,200,'valid chess solution with CSRF token succeeds');
my $lesson=GET 'http://localhost/Step01';$jar->add_cookie_header($lesson);
is($test->request($lesson)->code,200,'verified chess session retains first-lesson access');
my $outside=GET 'http://example.test/';
is($test->request($outside)->code,403,'local-only mode rejects an outside host');
{
    local $ENV{PERLACADEMY_CSRF_SECRET};delete $ENV{PERLACADEMY_CSRF_SECRET};
    ok(!eval {Plack::Util::load_psgi('bin/app.psgi');1},'foundation startup fails without a CSRF secret');
}
{
    local $ENV{PERLACADEMY_CSRF_SECURE};delete $ENV{PERLACADEMY_CSRF_SECURE};
    ok(!eval {Plack::Util::load_psgi('bin/app.psgi');1},'foundation startup fails without explicit cookie security mode');
}
done_testing;
