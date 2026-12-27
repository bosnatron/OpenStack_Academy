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
    for my $path ('/Step01', '/Step01/slackware', '/Step01/debian') {
        is($cb->(GET $path)->code, 302, "$path stays behind the chess entrance");
    }
    my $unlock = $cb->(POST '/api/chess/unlock', Content_Type => 'application/json',
        Content => JSON::PP::encode_json({puzzleId=>'queen-sacrifice-001',line=>[qw(a2c4 c3d2 c4c1 d2c1 c5b3)]}));
    is($unlock->code, 200, 'verified chess solution opens lesson selection');
    my $cookie = join('; ', map { my ($part) = split /;/; $part } $unlock->header('Set-Cookie'));
    my $choose = $cb->(GET '/Step01', Cookie => $cookie);
    is($choose->code, 200, 'Linux installation choice page opens');
    like($choose->content, qr{href="/Step01/slackware"}, 'Slackware card links to the guide');
    like($choose->content, qr{href="/Step01/debian"}, 'Debian card links to the guide');
    unlike($choose->content, qr/Kreiranje novih particija/, 'guide text is not shown before choosing');
    for my $path ('/Step01', '/Step01/slackware', '/Step01/debian') {
        my $res = $cb->(GET $path, Cookie => $cookie);
        is($res->code, 200, "$path opens after chess");
        like($res->content, qr{<button\b[^>]*class="academy-nav-button lesson-next"[^>]*disabled}, "$path keeps Next disabled");
        unlike($res->content, qr{href="/Step02"}, "$path does not unlock the second lesson");
        like($res->content, qr{<link\s+rel="canonical"\s+href="https://www\.perl\.ba\Q$path\E"\s*/?>}, "$path retains its public canonical URL");
    }
    my $slack = $cb->(GET '/Step01/slackware', Cookie => $cookie);
    like($slack->content, qr/Kreiranje novih particija/, 'Slackware displays the existing guide');
    like($slack->content, qr{class="academy-nav-button lesson-previous" href="/Step01"}, 'Slackware returns to the chooser');
    my $debian = $cb->(GET '/Step01/debian', Cookie => $cookie);
    like($debian->content, qr/Debian/, 'Debian page is identified');
    like($debian->content, qr/Instalacija Debiana 13/, 'Bosnian Debian guide is present');
    like($debian->content, qr/Installing Debian 13/, 'English Debian guide is present');
    like($debian->content, qr/setterm --foreground green/, 'guide includes practical terminal exercise');
    like($debian->content, qr/Verification note/, 'guide discloses verification limits');
    unlike($debian->content, qr/Kreiranje novih particija/, 'Debian guide is not the Slackware guide');
    like($debian->content, qr{class="academy-nav-button lesson-previous" href="/Step01"}, 'Debian returns to the chooser');
    for my $n (2..9) {
        my $path = sprintf '/Step%02d', $n;
        is($cb->(GET $path, Cookie => $cookie)->code, 302, "$path stays locked after visiting the choices");
    }
};
done_testing;
