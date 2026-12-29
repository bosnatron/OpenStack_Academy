package Academy::RegistrationRoutes;
use strict;
use warnings;
use Dancer2 appname=>'Web';
use Dancer2::Plugin::DBIC;
use Scalar::Util qw(blessed);
use Academy::Verification;
use Academy::EmailAddress qw(valid_email);
use Academy::DatabaseBinding;
use JSON::PP ();
my $enabled=0;
sub enabled { return $enabled }

# Explicit dependency injection only: no live mail service or registration
# route is enabled by default. The caller must provide the trusted flow, rate
# limiter and policy, plus the PSGI CSRF wrapper and DBIC session engine.
sub install {
    my ($class,%args)=@_;
    my ($flow,$rate,$policy)=@args{qw(flow rate policy)};
    die 'registration flow required' unless blessed($flow) && $flow->isa('Academy::RegistrationFlow');
    die 'rate limiter required' unless blessed($rate) && $rate->isa('Academy::RateLimit');
    die 'registration policy required' unless ref($policy) eq 'HASH';
    for my $key (qw(account_max source_max window)) {
        my $v=$policy->{$key};die 'registration limits required' unless defined($v) && !ref($v) && $v =~ /\A[1-9][0-9]{0,8}\z/;
    }
    die 'server-side DBIC sessions required' unless (config->{session} // '') eq 'DBIC';
    die 'default DBIC session connection required' unless (config->{engines}{session}{DBIC}{db_connection_name} // '') eq 'default';
    Academy::DatabaseBinding->require_same(schema('default')->storage->dbh,$flow->{verification}{dbh},$rate->{dbh});
    $enabled=1;
    for my $mode (qw(register recover verify)) {
        get "/academy/$mode" => sub {
            response_header 'Cache-Control'=>'no-store';
            return redirect '/' unless session('academy_unlocked');
            return template 'AcademyVerification',{registration_page=>$mode eq 'register',recovery_page=>$mode eq 'recover',
              confirmation_page=>$mode eq 'verify',unlocked=>1,previous_page=>'/academy/sign-in'};
        };
    }
    my $guard=sub {
        response_header 'Cache-Control'=>'no-store';content_type 'application/json';
        return request->env->{'academy.csrf_checked'} && session('academy_unlocked');
    };
    my $limited=sub {
        my ($namespace,$identifier)=@_;
        my $source=request->env->{REMOTE_ADDR} // '';
        my @buckets=({namespace=>"${namespace}_source",value=>$source,maximum=>$policy->{source_max},window=>$policy->{window}});
        push @buckets,{namespace=>"${namespace}_account",value=>lc($identifier),maximum=>$policy->{account_max},window=>$policy->{window}} if defined $identifier;
        my $ok=eval {$rate->consume(buckets=>\@buckets)};
        return defined($ok) ? ($ok ? 1 : 0) : undef;
    };
    post '/academy/api/register' => sub {
        unless ($guard->()) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        my $username=body_parameters->get('username');my $email=body_parameters->get('email');my $language=body_parameters->get('language') // 'bs';
        unless (eval {Academy::Verification->validate_registration(username=>$username,contact_email=>$email);1}
          && !ref($language) && ($language eq 'bs' || $language eq 'en')) {status 400;return JSON::PP::encode_json({error=>'invalid request'})}
        my $allow=$limited->('register',$email);
        unless (defined $allow) {status 503;return JSON::PP::encode_json({error=>'request unavailable'})}
        unless ($allow) {status 429;return JSON::PP::encode_json({error=>'request unavailable'})}
        my $ok=eval {$flow->request_registration(username=>$username,contact_email=>$email,language=>$language)};
        unless ($ok) {status 503;return JSON::PP::encode_json({error=>'request unavailable'})}
        status 202;return JSON::PP::encode_json({ok=>JSON::PP::true});
    };
    post '/academy/api/password-reset' => sub {
        unless ($guard->()) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        my $email=body_parameters->get('email');my $language=body_parameters->get('language') // 'bs';
        unless (valid_email($email) && !ref($language) && ($language eq 'bs' || $language eq 'en')) {status 400;return JSON::PP::encode_json({error=>'invalid request'})}
        my $allow=$limited->('reset',$email);
        unless (defined $allow) {status 503;return JSON::PP::encode_json({error=>'request unavailable'})}
        unless ($allow) {status 429;return JSON::PP::encode_json({error=>'request unavailable'})}
        my $ok=eval {$flow->request_reset(contact_email=>$email,language=>$language)};
        unless ($ok) {status 503;return JSON::PP::encode_json({error=>'request unavailable'})}
        status 202;return JSON::PP::encode_json({ok=>JSON::PP::true});
    };
    post '/academy/api/password-confirm' => sub {
        unless ($guard->()) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        my $allow=$limited->('confirm',undef);
        unless (defined $allow) {status 503;return JSON::PP::encode_json({error=>'request unavailable'})}
        unless ($allow) {status 429;return JSON::PP::encode_json({error=>'request unavailable'})}
        my $ok=eval {$flow->complete(token=>body_parameters->get('code'),new_password=>body_parameters->get('password'))};
        unless ($ok) {status 400;return JSON::PP::encode_json({error=>'verification unavailable'})}
        return JSON::PP::encode_json({ok=>JSON::PP::true});
    };
    return 1;
}
1;
