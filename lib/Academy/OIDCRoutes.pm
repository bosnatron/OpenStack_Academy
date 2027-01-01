package Academy::OIDCRoutes;
use strict;
use warnings;
use Dancer2 appname=>'Web';
use Dancer2::Plugin::DBIC;
use Dancer2::Plugin::OIDC;
use Academy::ExternalIdentity;
use Academy::SessionRegistry;
use Academy::Storage;
use Academy::RateLimit;

my $enabled=0;
sub enabled {return $enabled}
sub install {
    my ($class,%args)=@_;
    my $prepared=$args{prepared};die 'OIDC unavailable' unless ref($prepared) eq 'HASH';
    my $settings=config->{academy_foundation};my $dbh=schema('default')->storage->dbh;
    my $registry=Academy::SessionRegistry->new(dbh=>$dbh,max_age=>$settings->{session_max_age},idle_timeout=>$settings->{session_idle_timeout});
    my $storage=Academy::Storage->new(dbh=>$dbh);
    my $rate=Academy::RateLimit->new(dbh=>$dbh,secret=>$ENV{PERLACADEMY_RATE_SECRET});
    my $external=Academy::ExternalIdentity->new(dbh=>$dbh,issuer=>$prepared->{issuer});
    $enabled=1;
    post '/academy/api/oidc/start' => sub {
        response_header 'Cache-Control'=>'no-store';
        unless (request->env->{'academy.csrf_checked'} && session('academy_unlocked')) {status 403;return 'Authentication unavailable'}
        my $allowed=eval {$rate->consume(buckets=>[{namespace=>'oidc_start_source',value=>request->env->{REMOTE_ADDR} // '',
          maximum=>$settings->{login_source_max},window=>$settings->{login_window}}])};
        unless (defined $allowed) {status 503;return 'Authentication unavailable'}
        unless ($allowed) {status 429;return 'Authentication unavailable'}
        my $ok=eval {oidc('academy')->redirect_to_authorize(redirect_uri=>$prepared->{redirect_uri},target_url=>'/Step01');1};
        unless ($ok) {status 503;return 'Authentication unavailable'}
        return;
    };
    get '/academy/oidc/callback' => sub {
        response_header 'Cache-Control'=>'no-store';
        unless (session('academy_unlocked')) {status 403;return 'Authentication unavailable'}
        my $first_login=0;
        my $ok=eval {
            my $identity=oidc('academy')->get_token(redirect_uri=>$prepared->{redirect_uri});
            $storage->_transaction(sub {
                my $context=$external->authenticate(identity=>$identity);
                $registry->revoke(session_id=>session->id);
                app->change_session_id;
                $registry->register(session_id=>session->id,context=>$context);
                require Academy::FirstLogin;
                $first_login=Academy::FirstLogin->record(dbh=>$dbh,account_id=>$context->{account_id},learner_login=>1);
                return 1;
            });
            1;
        };
        unless ($ok) {status 401;return 'Authentication unavailable'}
        session academy_first_login_wisdom => ($first_login ? 1 : 0);
        return redirect '/Step01';
    };
    return 1;
}
1;
