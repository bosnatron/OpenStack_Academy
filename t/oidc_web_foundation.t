use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use Cwd qw(getcwd);
use FindBin;
use HTTP::Request::Common;
use HTTP::Cookies;
use Plack::Test;
use Plack::Util;
use URI;
use JSON::PP ();
use Test::MockModule;
use DBI;
our ($fixture_dir,$database,%OIDC_FIXTURE);
BEGIN {
    $fixture_dir=tempdir(CLEANUP=>1);$database="$fixture_dir/oidc-web.sqlite";
    require Academy::Migrations;
    Academy::Migrations->apply(database_path=>$database,migration_dir=>'migrations');
    my $root=getcwd();open my $config,'>',"$fixture_dir/config.yml" or die $!;
    print $config <<"YAML";
appname: Web
appdir: '$root'
canonical_site_url: 'http://localhost'
log: error
layout: main
charset: UTF-8
template: template_toolkit
session: DBIC
academy_foundation:
  session_max_age: 600
  session_idle_timeout: 120
  login_account_max: 5
  login_source_max: 10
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
    uri_base: 'http://localhost'
    realms:
      local:
        provider: DBIC
        schema_name: default
        users_resultset: LocalIdentity
        users_username_column: username
        users_password_column: password_hash
        users_password_check: check_password
  OIDC:
    provider:
      academy:
        id: fixture-client
        issuer: https://fixture.invalid
        well_known_url: https://fixture.invalid/wellknown
        scope: openid
        use_pkce: 1
        pkce_code_challenge_method: S256
        token_endpoint_grant_type: authorization_code
        store_mode: stash
YAML
    close $config;
    $ENV{DANCER_CONFDIR}=$fixture_dir;$ENV{PERLACADEMY_FOUNDATION_MODE}=1;$ENV{PERLACADEMY_LOCAL_AUTH_MODE}=1;$ENV{PERLACADEMY_OIDC_MODE}=1;
    $ENV{PERLACADEMY_CSRF_SECRET}='fictional-fixture-only-secret-0123456789';$ENV{PERLACADEMY_CSRF_SECURE}=0;
    $ENV{PERLACADEMY_RATE_SECRET}='fictional-rate-secret-for-testing-0123456789';$ENV{PERLACADEMY_OIDC_CLIENT_SECRET}='fictional-provider-secret';
}
local $ENV{MOJO_LOG_LEVEL}='error';local @ARGV=('version');
$OIDC_FIXTURE{key}='fictional-provider-signing-key';
my $provider=require "$FindBin::Bin/fixtures/oidc/Provider.pl";
{
    package FictionalRewriteUA;
    sub new {bless {ua=>$_[1]},$_[0]}
    sub get {my ($self,$url,@rest)=@_;$url =~ s!\Ahttps://fixture\.invalid!!;return $self->{ua}->get($url,@rest)}
    sub post {my ($self,$url,@rest)=@_;$url =~ s!\Ahttps://fixture\.invalid!!;return $self->{ua}->post($url,@rest)}
}
my $ua=FictionalRewriteUA->new($provider->ua);my $mock=Test::MockModule->new('OIDC::Client');$mock->redefine('user_agent'=>$ua);
{
    package FictionalOIDCWebProvider;
    use Dancer2 appname=>'Web';
    get '/authorize' => sub {
        my $redirect=request->param('redirect_uri');my $state=request->param('state');
        $main::OIDC_FIXTURE{nonce}=request->param('nonce');$main::OIDC_FIXTURE{challenge}=request->param('code_challenge');$main::OIDC_FIXTURE{used}=0;
        $main::OIDC_FIXTURE{challenge}='incorrect-fixture-challenge' if $main::OIDC_FIXTURE{bad_pkce};
        return status 400 unless request->param('response_type') eq 'code' && request->param('client_id') eq 'fixture-client'
          && request->param('code_challenge_method') eq 'S256' && $state && $main::OIDC_FIXTURE{nonce};
        redirect("$redirect?state=$state&code=fictional-code");
    };
}
my $db=DBI->connect("dbi:SQLite:dbname=$database",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_lessons(id,position,student_available) VALUES(1,1,1)');
my $app=Plack::Util::load_psgi('bin/app.psgi');my $test=Plack::Test->create($app);
sub request_with {
    my ($jar,$req)=@_;$jar->add_cookie_header($req);my $res=$test->request($req);$jar->extract_cookies($res);return $res;
}
sub flow {
    my ($failure)=@_;
    $OIDC_FIXTURE{bad_nonce}=($failure // '') eq 'nonce';$OIDC_FIXTURE{bad_signature}=($failure // '') eq 'signature';
    $OIDC_FIXTURE{bad_issuer}=($failure // '') eq 'issuer';$OIDC_FIXTURE{bad_audience}=($failure // '') eq 'audience';$OIDC_FIXTURE{expired}=($failure // '') eq 'expired';
    $OIDC_FIXTURE{bad_pkce}=($failure // '') eq 'pkce';
    $OIDC_FIXTURE{pkce_verified}=0;
    my $jar=HTTP::Cookies->new;my $home=request_with($jar,GET 'http://localhost/');
    my ($csrf)=$home->content =~ /<meta name="csrf-token" content="([^"]+)"/;
    die 'fixture CSRF token unavailable' unless $csrf;
    my $chess=JSON::PP::encode_json({puzzleId=>'queen-sacrifice-001',line=>[qw(a2c4 c3d2 c4c1 d2c1 c5b3)]});
    my $chess_response=request_with($jar,POST 'http://localhost/api/chess/unlock','X-CSRF-Token'=>$csrf,'Content-Type'=>'application/json',Content=>$chess);
    die 'fixture chess unavailable' unless $chess_response->code==200;
    my $signin=request_with($jar,GET 'http://localhost/academy/sign-in');
    die 'OIDC sign-in form unavailable' unless $signin->content =~ m!action="/academy/api/oidc/start"!;
    my $res=request_with($jar,POST 'http://localhost/academy/api/oidc/start','X-CSRF-Token'=>$csrf,Content=>[]);
    my @locations;
    for (1..3) {
        last unless $res->is_redirect;
        my $loc=$res->header('Location');push @locations,$loc;
        last if $loc eq '/Step01';
        my $next=URI->new_abs($loc,'http://localhost')->as_string;
        $res=request_with($jar,GET $next);
    }
    return ($res,$jar,\@locations);
}
my $anonymous=HTTP::Cookies->new;
is(request_with($anonymous,POST 'http://localhost/academy/api/oidc/start',Content=>[])->code,403,'OIDC initiation requires CSRF and chess');
is(request_with($anonymous,GET 'http://localhost/academy/oidc/callback?state=bad&code=bad')->code,403,'callback requires the chess session');
my ($good,$jar,$locations)=flow();
is($good->code,302,'fictional provider authenticates through the actual application');
is($good->header('Location'),'/Step01','successful callback goes to the fixed lesson route');
ok($OIDC_FIXTURE{pkce_verified},'fixture provider verified the PKCE verifier');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_external_identities'),1,'verified subject maps to an account');
is($db->selectrow_array(q{SELECT COUNT(*) FROM academy_account_roles WHERE role='learner' AND status='active'}),1,'external identity receives learner role');
is($db->selectrow_array(q{SELECT COUNT(*) FROM academy_account_roles WHERE role IN ('administrator','professor')}),0,'provider role claim grants no Academy role');
my ($fixture_account)=$db->selectrow_array('SELECT account_id FROM academy_external_identities');
$db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES(?,'approved',1,?)},undef,$fixture_account,$fixture_account);
my $overview=request_with($jar,GET 'http://localhost/academy/api/progress');
is($overview->code,200,'OIDC-created session can access its own learner progress');
is(JSON::PP::decode_json($overview->content)->{lessons}[0]{unlocked},1,'chess completion and initial progress are preserved');
is(request_with($jar,GET 'http://localhost/academy/api/classes')->code,403,'OIDC learner cannot access professor classes');
my $serialized=$db->selectcol_arrayref('SELECT session_data FROM academy_dancer_sessions');
unlike(join('',@$serialized),qr/fictional-access|fictional-provider-secret/,'provider tokens are not stored in any DBIC session');
my ($callback)=grep {/\/academy\/oidc\/callback\?/} @$locations;
ok($callback,'fictional callback was observed');
is(request_with($jar,GET $callback)->code,401,'callback replay is rejected');
is(request_with($jar,GET 'http://localhost/academy/oidc/callback?state=bad&code=bad')->code,401,'unknown state is rejected');
for my $failure (qw(nonce signature issuer audience expired pkce)) {
    my ($bad)=flow($failure);is($bad->code,401,"invalid $failure is rejected");
}
is($db->selectrow_array('SELECT COUNT(*) FROM academy_external_identities'),1,'invalid provider responses create no new identities');
my ($again,$again_jar)=flow();is($again->code,302,'known subject signs in again');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_external_identities'),1,'repeat subject reuses the original identity');
my $home=request_with($again_jar,GET 'http://localhost/');my ($csrf)=$home->content =~ /<meta name="csrf-token" content="([^"]+)"/;
for (1..2) {is(request_with($again_jar,POST 'http://localhost/academy/api/oidc/start','X-CSRF-Token'=>$csrf,Content=>[])->code,302,'allowed OIDC initiation is rate counted')}
is(request_with($again_jar,POST 'http://localhost/academy/api/oidc/start','X-CSRF-Token'=>$csrf,Content=>[])->code,429,'OIDC source rate limit blocks the next initiation');
$db->disconnect;
done_testing;
