package Academy::AuthRoutes;
use strict;
use warnings;
use Dancer2 appname=>'Web';
use Dancer2::Plugin::DBIC;
use Dancer2::Plugin::Auth::Extensible;
use Academy::LocalAuth;
use Academy::SessionRegistry;
use Academy::RateLimit;
use Academy::Storage;
use Academy::Storage qw(require_active_role);
use JSON::PP ();
use URI;

# Internal local-auth candidate. The only supported PSGI entry point must
# install Academy::CSRF; the per-request marker rejects bypasses. No external
# identity provider, registration transport or administrator is activated.
sub install_from_config {
    my ($class)=@_;
    die 'DBIC sessions required' unless (config->{session} // '') eq 'DBIC';
    my $settings=config->{academy_foundation};
    die 'authentication configuration required' unless ref($settings) eq 'HASH';
    my $auth=config->{plugins}{'Auth::Extensible'};
    die 'local provider configuration required' unless ref($auth) eq 'HASH' && $auth->{no_login_handler} && $auth->{no_default_pages} && !$auth->{reset_password_handler};
    my $base=config->{canonical_site_url};my $configured=$auth->{uri_base};
    die 'fixed canonical authentication base required' unless defined($base) && !ref($base) && defined($configured) && !ref($configured);
    $base =~ s!/$!!;$configured =~ s!/$!!;
    my $uri=URI->new($base);my $scheme=lc($uri->scheme // '');
    die 'fixed canonical authentication base required' unless $configured eq $base && $uri->can('host') && defined($uri->host) && length($uri->host)
      && !defined($uri->userinfo) && !defined($uri->query) && !defined($uri->fragment) && (($uri->path // '') eq '' || $uri->path eq '/');
    my $loopback=$scheme eq 'http' && ($ENV{PERLACADEMY_CSRF_SECURE} // '') eq '0' && (lc($uri->host) eq 'localhost' || $uri->host eq '127.0.0.1');
    die 'fixed canonical authentication base required' unless $scheme eq 'https' || $loopback;
    my $realm=$auth->{realms}{local};
    die 'local DBIC provider configuration required' unless ref($realm) eq 'HASH'
      && ($realm->{provider} // '') eq 'DBIC' && ($realm->{schema_name} // '') eq 'default'
      && ($realm->{users_resultset} // '') eq 'LocalIdentity'
      && ($realm->{users_username_column} // '') eq 'username'
      && ($realm->{users_password_column} // '') eq 'password_hash'
      && ($realm->{users_password_check} // '') eq 'check_password';
    for my $key (qw(login_account_max login_source_max login_window)) {
        my $value=$settings->{$key};
        die 'login limits required' unless defined($value) && !ref($value) && $value =~ /\A[1-9][0-9]{0,8}\z/;
    }
    my $dbh=schema('default')->storage->dbh;
    my %limits=(dbh=>$dbh,max_age=>$settings->{session_max_age},idle_timeout=>$settings->{session_idle_timeout});
    my $registry=Academy::SessionRegistry->new(%limits);
    my $storage=Academy::Storage->new(dbh=>$dbh);
    my $rate=Academy::RateLimit->new(dbh=>$dbh,secret=>$ENV{PERLACADEMY_RATE_SECRET});
    my $local=Academy::LocalAuth->new(dbh=>$dbh,authenticate=>sub {authenticate_user($_[0],$_[1],'local')});
    get '/academy/sign-in' => sub {
        return redirect '/' unless session('academy_unlocked');
        return redirect '/Step01' if Academy::ApiRoutes->learner_authorized(session->id);
        return redirect '/academy/waiting' if Academy::ApiRoutes->learner_signed_in(session->id);
        response_header 'Cache-Control'=>'no-store';
        my $registration_available=$INC{'Academy/RegistrationRoutes.pm'} && Academy::RegistrationRoutes->enabled;
        my $oidc_available=$INC{'Academy/OIDCRoutes.pm'} && Academy::OIDCRoutes->enabled;
        return template 'AcademySignIn',{canonical_url=>config->{canonical_site_url}.'/academy/sign-in',registration_available=>$registration_available,oidc_available=>$oidc_available};
    };
    get '/academy/admin/sign-in' => sub {
        return redirect '/academy/admin' if Academy::ApiRoutes->administrator_authorized(session->id);
        response_header 'Cache-Control'=>'no-store';
        return template 'AcademySignIn',{admin_signin=>1,canonical_url=>config->{canonical_site_url}.'/academy/admin/sign-in'};
    };
    my $login=sub {
        my ($administrator_only)=@_;
        response_header 'Cache-Control'=>'no-store';content_type 'application/json';
        unless (request->env->{'academy.csrf_checked'} && ($administrator_only || session('academy_unlocked'))) {
            status 403;return JSON::PP::encode_json({error=>'access unavailable'});
        }
        my $name=body_parameters->get('username');my $password=body_parameters->get('password');
        unless (defined($name) && !ref($name) && length($name)>=1 && length($name)<=100 && $name !~ /[\x00-\x20\x7f]/
            && defined($password) && !ref($password) && length($password)>=1 && length($password)<=1024) {
            status 401;return JSON::PP::encode_json({error=>'authentication unavailable'});
        }
        my $source=request->env->{REMOTE_ADDR} // '';
        my $allowed=eval {$rate->consume(buckets=>[
          {namespace=>'login_account',value=>lc($name),maximum=>$settings->{login_account_max},window=>$settings->{login_window}},
          {namespace=>'login_source',value=>$source,maximum=>$settings->{login_source_max},window=>$settings->{login_window}},
        ])};
        unless (defined $allowed) {status 503;return JSON::PP::encode_json({error=>'authentication unavailable'})}
        unless ($allowed) {status 429;return JSON::PP::encode_json({error=>'authentication unavailable'})}
        my $context=$local->authenticate(username=>$name,password=>$password);
        unless ($context) {status 401;return JSON::PP::encode_json({error=>'authentication unavailable'})}
        my $first_login=0;
        my $ok=eval {$storage->_transaction(sub {
            if ($administrator_only) {
                my $authorized=eval {require_active_role($dbh,$context->{account_id},'administrator');1};
                return 0 unless $authorized;
            }
            $registry->revoke(session_id=>session->id);
            app->change_session_id;
            $registry->register(session_id=>session->id,context=>$context);
            require Academy::FirstLogin;
            $first_login=Academy::FirstLogin->record(dbh=>$dbh,account_id=>$context->{account_id},learner_login=>!$administrator_only);
            return 1;
        })};
        unless (defined $ok) {status 503;return JSON::PP::encode_json({error=>'authentication unavailable'})}
        unless ($ok) {status 401;return JSON::PP::encode_json({error=>'authentication unavailable'})}
        session academy_first_login_wisdom => ($first_login ? 1 : 0);
        return JSON::PP::encode_json({ok=>JSON::PP::true});
    };
    post '/academy/api/login' => sub {$login->(0)};
    post '/academy/api/admin/login' => sub {$login->(1)};
    post '/academy/api/logout' => sub {
        response_header 'Cache-Control'=>'no-store';content_type 'application/json';
        unless (request->env->{'academy.csrf_checked'}) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        my $ok=eval {$storage->_transaction(sub {
            $registry->revoke(session_id=>session->id);app->change_session_id;return 1;
        })};
        unless ($ok) {status 503;return JSON::PP::encode_json({error=>'authentication unavailable'})}
        session academy_first_login_wisdom => 0;
        return JSON::PP::encode_json({ok=>JSON::PP::true});
    };
    return 1;
}
1;
