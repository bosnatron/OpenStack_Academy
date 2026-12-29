use strict;
use warnings;
use utf8;
use Encode qw(decode);
use Test::More;
use File::Temp qw(tempdir);
use FindBin;
use Plack::Test;
use HTTP::Request::Common;
use HTTP::Cookies;
our ($testdir,$database);
BEGIN {
    $testdir=tempdir(CLEANUP=>1);$database="$testdir/session.sqlite";
    require Academy::Migrations;
    Academy::Migrations->apply(database_path=>$database,migration_dir=>'migrations');
    open my $config,'>',"$testdir/config.yml" or die $!;
    print $config <<"YAML";
appname: SessionFixture
session: DBIC
engines:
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
    $ENV{DANCER_CONFDIR}=$testdir;
}
use Academy::Password qw(hash_password);
use Academy::CSRF;
{
    package DancerSessionFixture;
    use Dancer2;
    use Dancer2::Plugin::DBIC;
    use Dancer2::Plugin::Auth::Extensible;
    use Academy::LocalAuth;
    use Academy::SessionRegistry;
    use Academy::Verification;
    use Academy::VerificationDelivery;
    use Academy::RateLimit;
    use Email::Sender::Transport::Test;
    my $schema=schema('default');my $dbh=$schema->storage->dbh;
    $dbh->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1)');
    $dbh->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'learner','active')});
    $dbh->do('INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(?,?,?,?)',undef,1,'fixture','fixture@example.test',Academy::Password::hash_password('fictional-password'));
    my $registry=Academy::SessionRegistry->new(dbh=>$dbh,max_age=>600,idle_timeout=>120);
    my $verification=Academy::Verification->new(dbh=>$dbh);
    my $transport=Email::Sender::Transport::Test->new;
    my $delivery=Academy::VerificationDelivery->new(from=>'academy@example.test',transport=>$transport);
    my $rate=Academy::RateLimit->new(dbh=>$dbh,secret=>'fictional-rate-limit-secret-0123456789');
    sub test_dbh {$dbh}
    sub fixture_deliveries {return [$transport->deliveries]}
    sub fixture_issue_reset {
        my ($username)=@_;
        my $row=$dbh->selectrow_hashref('SELECT account_id,contact_email FROM academy_local_identities WHERE username=?',undef,$username) or die 'fixture user missing';
        my $token=$verification->issue(account_id=>$row->{account_id},purpose=>'reset_password',expires_at=>time+300);
        $delivery->send_challenge(to=>$row->{contact_email},token=>$token,purpose=>'reset_password',language=>'en');
        return 1;
    }
    get '/start' => sub {return session->id};
    get '/csrf-form' => sub {my $id=session->id;content_type 'text/html';return '<html><head></head><body><form method="post" action="/sign-in"></form></body></html>'};
    post '/fixture-json' => sub {return 'accepted'};
    post '/fixture-register' => sub {
        my $p=$verification->register_learner(username=>body_parameters->get('username'),contact_email=>body_parameters->get('email'),expires_at=>time+300);
        $delivery->send_challenge(to=>$p->{delivery_email},token=>$p->{verification_token},purpose=>'create_password',language=>'en');
        status 202;return 'verification sent';
    };
    post '/fixture-confirm' => sub {
        my $ok=eval {$verification->consume_and_set_password(token=>body_parameters->get('token'),new_password=>body_parameters->get('password'))};
        unless ($ok) {status 400;return 'verification unavailable'}
        return 'verified';
    };
    post '/sign-in' => sub {
        my $old_id=session->id;
        my $name=body_parameters->get('username') // '';
        unless (!ref($name) && length($name)>0 && length($name)<=100) {status 401;return 'denied'}
        my $source=request->address // '';
        my $allowed=$rate->consume(buckets=>[
            {namespace=>'login_account',value=>lc($name),maximum=>10,window=>60},
            {namespace=>'login_source',value=>$source,maximum=>100,window=>60},
        ]);
        unless ($allowed) {status 429;return 'temporarily unavailable'}
        my $local=Academy::LocalAuth->new(dbh=>$dbh,authenticate=>sub {authenticate_user($_[0],$_[1],'local')});
        my $ctx=$local->authenticate(username=>$name,password=>body_parameters->get('password'));
        unless ($ctx) {status 401;return 'denied'}
        # Retire any authority on the pre-rotation ID before changing it.
        $registry->revoke(session_id=>$old_id);
        app->change_session_id;
        my $new_id=session->id;
        $registry->register(session_id=>$new_id,context=>$ctx);
        session fixture_marker => 'fictional-persisted';
        session unicode_marker => 'Čas i rješenje';
        return $new_id;
    };
    get '/protected' => sub {
        my $value=eval {$registry->perform(session_id=>session->id,role=>'learner',action=>sub {$_[0]{account_id}})};
        unless ($value) {status 401;return 'denied'}
        return "$value";
    };
    post '/sign-out' => sub {$registry->revoke(session_id=>session->id);app->destroy_session;return 'signed out'};
}
sub cookie {my ($res)=@_;my $value=$res->header('Set-Cookie') // '';return (split /;/,$value)[0]}
my $app=DancerSessionFixture->to_app;
test_psgi app=>$app,client=>sub {
    my ($cb)=@_;
    my $start=$cb->(GET '/start');my $old_id=$start->content;my $old_cookie=cookie($start);
    ok($old_cookie && $old_id,'framework creates an anonymous server session');
    like($start->header('Set-Cookie') // '',qr/HttpOnly/i,'fixture cookie is HttpOnly');
    my $bad=$cb->(POST '/sign-in',Cookie=>$old_cookie,Content=>[username=>'fixture',password=>'wrong']);
    is($bad->code,401,'wrong credential cannot sign in');
    my $login=$cb->(POST '/sign-in',Cookie=>$old_cookie,Content=>[username=>'fixture',password=>'fictional-password']);
    is($login->code,200,'Auth::Extensible login succeeds in isolated fixture');
    my $new_id=$login->content;my $new_cookie=cookie($login);
    isnt($new_id,$old_id,'Dancer rotates the session ID on login');
    ok($new_cookie && $new_cookie ne $old_cookie,'login sends a rotated session cookie');
    is($cb->(GET '/protected',Cookie=>$old_cookie)->code,401,'pre-login cookie cannot access protected route');
    is($cb->(GET '/protected',Cookie=>$new_cookie)->content,'1','new cookie accesses guarded fictional account');
    my $dbh=DancerSessionFixture::test_dbh();
    my ($old_data)=$dbh->selectrow_array('SELECT session_data FROM academy_dancer_sessions WHERE sessions_id=?',undef,$new_id);
    my $again=$cb->(POST '/sign-in',Cookie=>$new_cookie,Content=>[username=>'fixture',password=>'fictional-password']);
    is($again->code,200,'authenticated session can sign in again');
    my $third_id=$again->content;my $third_cookie=cookie($again);
    isnt($third_id,$new_id,'signing in again rotates the session ID');
    $dbh->do('INSERT INTO academy_dancer_sessions(sessions_id,session_data) VALUES(?,?)',undef,$new_id,$old_data);
    is($cb->(GET '/protected',Cookie=>$new_cookie)->code,401,'restored old session row cannot restore retired authority');
    is($cb->(GET '/protected',Cookie=>$third_cookie)->content,'1','newly rotated session retains authority');
    my $program=q{use Academy::Schema;use Dancer2::Session::DBIC;my($path,$id)=@ARGV;my $s=Academy::Schema->connect("dbi:SQLite:dbname=$path",q{},q{},{RaiseError=>1});my $e=Dancer2::Session::DBIC->new(schema=>$s);my $data=$e->_retrieve($id);print $data->{fixture_marker};};
    open my $child,'-|',$^X,'-Ilib','-e',$program,$database,$third_id or die $!;my $from_child=<$child>;close $child or die 'fixture subprocess failed';
    is($from_child,'fictional-persisted','fresh Perl process reads Dancer DBIC session data');
    my $unicode_program=q{use Academy::Schema;use Dancer2::Session::DBIC;use Encode qw(encode);my($path,$id)=@ARGV;my $s=Academy::Schema->connect("dbi:SQLite:dbname=$path",q{},q{},{RaiseError=>1});my $e=Dancer2::Session::DBIC->new(schema=>$s);my $data=$e->_retrieve($id);binmode STDOUT;print encode('UTF-8',$data->{unicode_marker});};
    open my $unicode_child,'-|',$^X,'-Ilib','-e',$unicode_program,$database,$third_id or die $!;my $unicode=<$unicode_child>;close $unicode_child or die 'unicode subprocess failed';
    is(decode('UTF-8',$unicode),'Čas i rješenje','fresh Perl process preserves Unicode Dancer session data');
    my $strict_program=q{use Academy::Schema;use Academy::Storage;use Dancer2::Session::DBIC;use Encode qw(encode);my($path,$id)=@ARGV;my $s=Academy::Schema->connect("dbi:SQLite:dbname=$path",q{},q{},{RaiseError=>1});my $d=$s->storage->dbh;$d->do('PRAGMA foreign_keys=ON');Academy::Storage->new(dbh=>$d);my $e=Dancer2::Session::DBIC->new(schema=>$s);my $data=$e->_retrieve($id);binmode STDOUT;print encode('UTF-8',$data->{unicode_marker});};
    open my $strict_child,'-|',$^X,'-Ilib','-e',$strict_program,$database,$third_id or die $!;my $strict_unicode=<$strict_child>;close $strict_child or die 'strict unicode subprocess failed';
    is(decode('UTF-8',$strict_unicode),'Čas i rješenje','fresh configured SQLite connection preserves Unicode session data');
    my ($third_data)=$dbh->selectrow_array('SELECT session_data FROM academy_dancer_sessions WHERE sessions_id=?',undef,$third_id);
    is($cb->(POST '/sign-out',Cookie=>$third_cookie)->content,'signed out','sign-out revokes and destroys session');
    $dbh->do('INSERT INTO academy_dancer_sessions(sessions_id,session_data) VALUES(?,?)',undef,$third_id,$third_data);
    is($cb->(GET '/protected',Cookie=>$third_cookie)->code,401,'restored logged-out session row cannot restore authority');
    my $registration=$cb->(POST '/fixture-register',Content=>[username=>'new-learner',email=>'new-learner@example.test']);
    is($registration->code,202,'fictional registration sends a verification message');
    is($registration->content,'verification sent','registration response does not reveal the code');
    my $pending_start=$cb->(GET '/start');my $pending_cookie=cookie($pending_start);
    is($cb->(POST '/sign-in',Cookie=>$pending_cookie,Content=>[username=>'new-learner',password=>'new-fictional-password'])->code,401,'pending learner cannot sign in before verification');
    my $messages=DancerSessionFixture::fixture_deliveries();
    is(scalar @$messages,1,'only the in-memory test transport received a message');
    my $body=$messages->[0]{email}->object->body_str;my ($code)=$body =~ /\b([0-9a-f]{64})\b/;
    ok($code,'fictional message contains a one-time code');
    is($cb->(POST '/fixture-confirm',Content=>[token=>('f' x 64),password=>'new-fictional-password'])->code,400,'wrong code cannot set a password');
    is($cb->(POST '/fixture-confirm',Content=>[token=>$code,password=>'new-fictional-password'])->content,'verified','received code allows first password creation');
    is($cb->(POST '/fixture-confirm',Content=>[token=>$code,password=>'another-fictional-password'])->code,400,'used code cannot set a second password');
    my $new_login=$cb->(POST '/sign-in',Cookie=>$pending_cookie,Content=>[username=>'new-learner',password=>'new-fictional-password']);
    is($new_login->code,200,'verified learner can sign in through the real DBIC provider');
    my $learner_cookie=cookie($new_login);
    is($cb->(GET '/protected',Cookie=>$learner_cookie)->code,200,'new learner has an active registered session');
    ok(DancerSessionFixture::fixture_issue_reset('new-learner'),'fixture issues a password-reset code');
    $messages=DancerSessionFixture::fixture_deliveries();
    $body=$messages->[1]{email}->object->body_str;($code)=$body =~ /\b([0-9a-f]{64})\b/;
    ok($code,'fixture reset message contains a one-time code');
    is($cb->(POST '/fixture-confirm',Content=>[token=>$code,password=>'replacement-fictional-password'])->content,'verified','reset code sets the replacement password');
    is($cb->(GET '/protected',Cookie=>$learner_cookie)->code,401,'password reset invalidates the earlier session');
    is($cb->(POST '/sign-in',Cookie=>$pending_cookie,Content=>[username=>'new-learner',password=>'new-fictional-password'])->code,401,'old password is rejected after reset');
    is($cb->(POST '/sign-in',Cookie=>$pending_cookie,Content=>[username=>'new-learner',password=>'replacement-fictional-password'])->code,200,'replacement password can sign in');
    for (1..10) {
        is($cb->(POST '/sign-in',Cookie=>$pending_cookie,Content=>[username=>'absent-fixture',password=>'wrong'])->code,401,'unavailable account gets a generic failure');
    }
    is($cb->(POST '/sign-in',Cookie=>$pending_cookie,Content=>[username=>'absent-fixture',password=>'wrong'])->code,429,'configured account rate limit blocks the next request');
    is($cb->(POST '/sign-in',Cookie=>$pending_cookie,Content=>[username=>'another-absent-fixture',password=>'wrong'])->code,401,'another account remains within its own fixture limit');
};
my $csrf=Academy::CSRF->wrap($app,secret=>'fictional-fixture-only-secret-0123456789',secure=>0);
test_psgi app=>$csrf,client=>sub {
    my ($cb)=@_;my $jar=HTTP::Cookies->new;
    my $form=$cb->(GET 'http://localhost/csrf-form');$jar->extract_cookies($form);
    my ($token)=$form->content =~ /<meta name="csrf-token" content="([^"]+)"/;
    ok($token,'CSRF-protected login fixture exposes a form token');
    my $missing=POST 'http://localhost/sign-in',Content=>[username=>'fixture',password=>'fictional-password'];$jar->add_cookie_header($missing);
    is($cb->($missing)->code,403,'login without CSRF token is rejected');
    my $sign_in=POST 'http://localhost/sign-in',Content=>[username=>'fixture',password=>'fictional-password',xsrf_token=>$token];$jar->add_cookie_header($sign_in);
    my $signed=$cb->($sign_in);$jar->extract_cookies($signed);
    is($signed->code,200,'valid login and CSRF form token succeed together');
    my $json=POST 'http://localhost/fixture-json','Content-Type'=>'application/json','X-CSRF-Token'=>$token,Content=>'{}';$jar->add_cookie_header($json);
    is($cb->($json)->code,200,'JSON POST with CSRF header succeeds');
    my $no_logout=POST 'http://localhost/sign-out',Content=>[];$jar->add_cookie_header($no_logout);
    is($cb->($no_logout)->code,403,'logout without CSRF token is rejected');
    my $sign_out=POST 'http://localhost/sign-out','X-CSRF-Token'=>$token,Content=>[];$jar->add_cookie_header($sign_out);
    is($cb->($sign_out)->code,200,'logout with CSRF header succeeds');
};
done_testing;
