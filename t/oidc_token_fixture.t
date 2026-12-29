use strict;
use warnings;
use Test::More;
use Crypt::JWT qw(encode_jwt);
use MIME::Base64 qw(encode_base64url);
use Log::Any qw($log);
use OIDC::Client;

# A fictional key for a local verification fixture; this config is not used by
# the Academy and does not exercise the complete browser authorization flow.
my $key = 'fictional-fixture-key-not-a-provider-secret';
my $client = OIDC::Client->new(
    log => $log,
    config => {provider=>'fixture', id=>'academy-fixture', secret=>$key},
    provider_metadata => {issuer=>'https://fixture.invalid'},
    kid_keys => {keys=>[{kid=>'fixture-key',kty=>'oct',k=>encode_base64url($key)}]},
);
sub make_token {
    my (%overrides)=@_;
    return encode_jwt(
        payload=>{iss=>'https://fixture.invalid',aud=>'academy-fixture',
                  sub=>'fictional-user',nonce=>'fictional-nonce',iat=>time,
                  exp=>time+300,%overrides},
        key=>$key, alg=>'HS256', extra_headers=>{kid=>'fixture-key'});
}
my $last_error;
sub validates {
    my ($token)=@_;
    my $ok=eval { $client->verify_jwt_token(token=>$token, expected_audience=>'academy-fixture', expected_nonce=>'fictional-nonce'); 1 } || 0;
    $last_error=$@;
    return $ok;
}
ok(validates(make_token()), 'correct signed fictional token accepted') or diag($last_error);
ok(!validates(make_token(iss=>'https://other.invalid')), 'wrong issuer rejected');
ok(!validates(make_token(aud=>'another-application')), 'wrong audience rejected');
ok(!validates(make_token(nonce=>'incorrect-nonce')), 'wrong nonce rejected');
ok(!validates(make_token(exp=>time-3600)), 'expired token rejected');
my $wrong_key = encode_jwt(payload=>{iss=>'https://fixture.invalid',aud=>'academy-fixture',nonce=>'fictional-nonce',exp=>time+300},key=>'another-fictional-key',alg=>'HS256',extra_headers=>{kid=>'fixture-key'});
ok(!validates($wrong_key), 'token signed by a different fixture key rejected');
done_testing;
