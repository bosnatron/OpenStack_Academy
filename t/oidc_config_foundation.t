use strict;
use warnings;
use Test::More;
use Storable qw(dclone);
use Academy::OIDCConfig;
my $base={log=>'error',canonical_site_url=>'https://www.example.test',plugins=>{OIDC=>{provider=>{academy=>{
    id=>'fictional-client',issuer=>'https://fixture.invalid',well_known_url=>'https://fixture.invalid/wellknown',
    scope=>'openid',use_pkce=>1,pkce_code_challenge_method=>'S256',token_endpoint_grant_type=>'authorization_code',store_mode=>'stash',
}}}}};
sub denied {my ($change,$message)=@_;my $c=dclone($base);$change->($c);ok(!eval {Academy::OIDCConfig->prepare($c,'fictional-secret');1},$message)}
my $valid=dclone($base);my $out=Academy::OIDCConfig->prepare($valid,'fictional-secret');
is($out->{redirect_uri},'https://www.example.test/academy/oidc/callback','fixed callback uses configured canonical origin');
is($out->{issuer},'https://fixture.invalid','trusted issuer is retained');
is($valid->{plugins}{OIDC}{provider}{academy}{secret},'fictional-secret','runtime secret is injected without a default');
ok(!eval {Academy::OIDCConfig->prepare(dclone($base),undef);1},'missing secret prevents startup');
denied(sub {$_[0]{plugins}{OIDC}{provider}{other}={}},'multiple providers are rejected');
denied(sub {$_[0]{plugins}{OIDC}{provider}{academy}{secret}='stored'},'secret in config is rejected');
denied(sub {$_[0]{plugins}{OIDC}{provider}{academy}{use_pkce}=0},'PKCE is mandatory');
denied(sub {$_[0]{plugins}{OIDC}{provider}{academy}{pkce_code_challenge_method}='plain'},'plain PKCE is rejected');
denied(sub {$_[0]{plugins}{OIDC}{provider}{academy}{token_endpoint_grant_type}='client_credentials'},'non-authorization-code grant is rejected');
denied(sub {$_[0]{plugins}{OIDC}{provider}{academy}{store_mode}='session'},'provider tokens cannot be persisted in session');
denied(sub {$_[0]{plugins}{OIDC}{provider}{academy}{scope}='email'},'openid scope is mandatory');
denied(sub {$_[0]{plugins}{OIDC}{provider}{academy}{signin_redirect_path}='/alternate'},'automatic callback routes are rejected');
denied(sub {$_[0]{plugins}{OIDC}{provider}{academy}{well_known_url}='https://other.invalid/.well-known'},'different discovery host is rejected');
denied(sub {$_[0]{plugins}{OIDC}{provider}{academy}{issuer}='http://fixture.invalid'},'insecure issuer is rejected');
denied(sub {$_[0]{canonical_site_url}='http://remote.invalid'},'insecure remote callback is rejected');
denied(sub {$_[0]{log}='debug'},'verbose logging is rejected');
{
    local $ENV{PERLACADEMY_CSRF_SECURE}=0;my $c=dclone($base);$c->{canonical_site_url}='http://localhost';
    is(Academy::OIDCConfig->prepare($c,'fictional-secret')->{redirect_uri},'http://localhost/academy/oidc/callback','explicit insecure loopback fixture is allowed');
}
done_testing;
