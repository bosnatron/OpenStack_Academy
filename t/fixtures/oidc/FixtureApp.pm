package FixtureApp;
use strict;
use warnings;
use Dancer2;
use Scalar::Util qw(blessed);
use Try::Tiny;
BEGIN {
    set log=>'error';
    set engines=>{session=>{DBIC=>{db_connection_name=>'default',is_http_only=>1,cookie_same_site=>'Lax'}}};
    set session=>'DBIC';
    set plugins=>{DBIC=>{default=>{dsn=>'dbi:SQLite:dbname='.$main::OIDC_FIXTURE{db},schema_class=>'Academy::Schema',options=>{on_connect_do=>['PRAGMA foreign_keys = ON']}}},'Auth::Extensible'=>{
        no_login_handler=>1,no_default_pages=>1,realms=>{local=>{provider=>'DBIC',schema_name=>'default',users_resultset=>'LocalIdentity',users_username_column=>'username',users_password_column=>'password_hash',users_password_check=>'check_password'}}
    },OIDC=>{
        authentication_error_path=>'/auth-error',
        provider=>{fixture=>{id=>'fixture-client',secret=>'fictional-provider-secret',issuer=>'https://fixture.invalid',
          well_known_url=>'/wellknown',scope=>'openid',use_pkce=>1}},
    }};
}
use Dancer2::Plugin::DBIC;
use Dancer2::Plugin::OIDC;
use Dancer2::Plugin::Auth::Extensible;
use Academy::ExternalIdentity;
use Academy::LocalAuth;
use Academy::SessionRegistry;
use Academy::Storage;
use Academy::Portal;
use JSON::PP ();
my $dbh=schema('default')->storage->dbh;
my $external=Academy::ExternalIdentity->new(dbh=>$dbh,issuer=>'https://fixture.invalid');
my $registry=Academy::SessionRegistry->new(dbh=>$dbh,max_age=>600,idle_timeout=>120);
my $storage=Academy::Storage->new(dbh=>$dbh);
my $portal=Academy::Portal->new(dbh=>$dbh,max_age=>600,idle_timeout=>120);
my $local_auth=Academy::LocalAuth->new(dbh=>$dbh,authenticate=>sub {authenticate_user($_[0],$_[1],'local')});
sub test_dbh {$dbh}
get '/fixture/chess' => sub {session academy_unlocked=>1;return 'chess completed'};
get '/fixture/chess-status' => sub {return session('academy_unlocked') ? 'completed' : 'not completed'};
get '/protected' => sub {
    my $identity=oidc->get_valid_identity();
    if ($identity) {
        my $ok=eval {$registry->perform(session_id=>session->id,role=>'learner',action=>sub {$_[0]{account_id}})};
        unless ($ok) {status 401;return 'authentication error'}
        return $identity->{subject};
    }
    oidc->redirect_to_authorize(redirect_uri=>'http://localhost/oidc/callback',target_url=>'/protected');
};
get '/auth-error' => sub {status 401;return 'authentication error'};
# Fixture routes: the session identifier comes from Dancer, never the query.
get '/portal/overview' => sub {
    my $result=eval {$portal->execute(session->id,'learner.overview',{})};
    unless ($result) {$main::OIDC_FIXTURE{portal_error}="$@";status 403;return 'access unavailable'}
    content_type 'application/json';
    return JSON::PP::encode_json($result->{data});
};
get '/portal/classes' => sub {
    my $result=eval {$portal->execute(session->id,'professor.list_classes',{})};
    unless ($result) {status 403;return 'access unavailable'}
    content_type 'application/json';
    return JSON::PP::encode_json($result->{data});
};
get '/csrf-fixture' => sub {
    content_type 'text/html';
    return '<html><head></head><body>Fictional fixture</body></html>';
};
post '/portal/study' => sub {
    my $result=eval {$portal->execute(session->id,'learner.begin_study',{lesson_id=>1})};
    unless ($result) {status 403;return 'access unavailable'}
    return 'study started';
};
post '/local-login' => sub {
    my $context=$local_auth->authenticate(username=>body_parameters->get('username'),password=>body_parameters->get('password'));
    unless ($context) {status 401;return 'authentication error'}
    $storage->_transaction(sub {
        $registry->revoke(session_id=>session->id);
        app->change_session_id;
        $registry->register(session_id=>session->id,context=>$context);
        return 1;
    });
    return 'signed in';
};
get '/oidc/callback' => sub {
    return try {
        my $identity=oidc->get_token(redirect_uri=>'http://localhost/oidc/callback');
        $storage->_transaction(sub {
            my $context=$external->authenticate(identity=>$identity);
            my $old=session->id;
            $registry->revoke(session_id=>$old);
            app->change_session_id;
            $registry->register(session_id=>session->id,context=>$context);
            return 1;
        });
        redirect('http://localhost/protected');
    } catch {
        my $error=$_;
        die $error unless blessed($error) && $error->isa('OIDC::Client::Error');
        status 401;
        return 'authentication error';
    };
};
get '/authorize' => sub {
    my $redirect=request->param('redirect_uri');
    my $state=request->param('state');
    $main::OIDC_FIXTURE{nonce}=request->param('nonce');
    $main::OIDC_FIXTURE{challenge}=request->param('code_challenge');
    $main::OIDC_FIXTURE{challenge}='incorrect-challenge' if $main::OIDC_FIXTURE{bad_pkce};
    $main::OIDC_FIXTURE{used}=0;
    return status 400 unless request->param('response_type') eq 'code' && request->param('client_id') eq 'fixture-client'
      && request->param('code_challenge_method') eq 'S256' && $state && $main::OIDC_FIXTURE{nonce};
    redirect("$redirect?state=$state&code=fictional-code");
};
1;
