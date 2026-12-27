use strict;
use warnings;
use Test::More;
use Plack::Test;
use HTTP::Request::Common;
use JSON::PP ();
use Web;

my $app = Web->to_app;
test_psgi app => $app, client => sub {
    my $cb = shift;
    for my $origin ('http://127.0.0.1:5001', 'https://www.perl.ba', 'https://untrusted.example') {
        my $res = $cb->(GET "$origin/?tracking=example");
        is($res->code, 200, "homepage stays accessible for $origin");
        my @canonical = $res->content =~ m{<link\s+rel="canonical"\s+href="([^"]+)"\s*/?>}g;
        is_deeply(\@canonical, ['https://www.perl.ba/'], "homepage has one fixed canonical URL for $origin");
    }
    my $unlock = $cb->(POST '/api/chess/unlock', Content_Type => 'application/json',
        Content => JSON::PP::encode_json({puzzleId=>'queen-sacrifice-001',line=>[qw(a2c4 c3d2 c4c1 d2c1 c5b3)]}));
    is($unlock->code, 200, 'existing chess solution opens the lesson index');
    my $cookie = join('; ', map { my ($part) = split /;/; $part } $unlock->header('Set-Cookie'));
    for my $n (1 .. 9) {
        my $path = sprintf '/Step%02d', $n;
        my $res = $cb->(GET "http://127.0.0.1:5001$path?tracking=example", Cookie => $cookie);
        if ($n > 1) {
            is($res->code, 302, "$path remains locked after chess");
            next;
        }
        is($res->code, 200, "$path remains available locally after unlock");
        my @canonical = $res->content =~ m{<link\s+rel="canonical"\s+href="([^"]+)"\s*/?>}g;
        is_deeply(\@canonical, ["https://www.perl.ba$path"], "$path has the correct public canonical URL");
    }
    my $license = $cb->(GET 'http://127.0.0.1:5001/license.html');
    is($license->code, 200, 'license page stays accessible locally');
    like($license->content, qr{<link\s+rel="canonical"\s+href="https://www\.perl\.ba/license\.html"\s*/?>}, 'license has public canonical URL');
};
done_testing;
