use strict;
use warnings;
use Test::More;
use Plack::Request;
use Academy::CSRFMiddleware;

my $mw=Academy::CSRFMiddleware->new(secret=>'fictional-csrf-fixture-secret-0123456789',cookie_name=>'testcsrf');
$mw->prepare_app;
sub request {my ($cookie)=@_;return Plack::Request->new({REQUEST_METHOD=>'GET',PATH_INFO=>'/',SERVER_NAME=>'localhost',SERVER_PORT=>80,defined($cookie)?(HTTP_COOKIE=>"testcsrf=$cookie"):()})}
my $first=$mw->generate_token(request(),{},[]);
like($first,qr/\A[0-9a-f]{64}--[0-9a-f]{40}\z/,'new token has 32 random bytes and middleware signature');
ok(!$mw->invalid_signature($first),'new token uses the established middleware signature');
is($mw->generate_token(request($first),{},[]),$first,'valid signed token is retained for the session');
my $second=$mw->generate_token(request(),{},[]);
isnt($second,$first,'independently generated tokens differ');
my $replacement=$mw->generate_token(request(('0'x64).'--'.('0'x40)),{},[]);
isnt($replacement,('0'x64).'--'.('0'x40),'invalidly signed cookie is replaced');
ok(!$mw->invalid_signature($replacement),'replacement token is correctly signed');
{
    no warnings 'redefine';
    local *Crypt::URandom::urandom=sub {die 'fictional random-source failure'};
    ok(!eval {$mw->generate_token(request(),{},[]);1},'random-source failure does not fall back to weak token');
}
{
    no warnings 'redefine';
    local *Crypt::URandom::urandom=sub {return 'short'};
    ok(!eval {$mw->generate_token(request(),{},[]);1},'short random-source output is rejected');
}
done_testing;
