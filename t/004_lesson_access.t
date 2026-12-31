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
    for my $n (1 .. 9) {
        my $path = sprintf '/Step%02d', $n;
        my $res = $cb->(GET $path);
        is($res->code, 302, "$path remains gated before chess");
    }
    my $unlock = $cb->(POST '/api/chess/unlock', Content_Type => 'application/json',
        Content => JSON::PP::encode_json({puzzleId=>'queen-sacrifice-001',line=>[qw(a2c4 c3d2 c4c1 d2c1 c5b3)]}));
    is($unlock->code, 200, 'verified chess solution opens the index');
    my $cookie = join('; ', map { my ($part) = split /;/; $part } $unlock->header('Set-Cookie'));
    my $index = $cb->(GET '/', Cookie => $cookie);
    is($index->code, 200, 'index remains available');
    like($index->content, qr{class="academy-nav-button lesson-next" href="/Step01"}, 'homepage Next opens Linux installation');
    my @locks = $index->content =~ /class="lesson-locked"/g;
    is(scalar @locks, 10, 'ten lessons are visibly locked');
    like($index->content, qr{<strong>Vim</strong>.*?<strong>tmux</strong>.*?<strong>Lynx</strong>.*?<strong>Server</strong>}s, 'tmux and Lynx follow Vim as separate locked cards');
    unlike($index->content, qr{href="[^"]*(?:tmux|lynx)[^"]*"}i, 'new locked cards have no links');
    unlike($index->content, qr{href="/Step0[2-9]"}, 'locked lessons are not links');
    my $first = $cb->(GET '/Step01', Cookie => $cookie);
    is($first->code, 200, 'Linux installation is available');
    like($first->content, qr{<button\b[^>]*class="academy-nav-button lesson-next"[^>]*disabled}, 'Linux Next is a disabled button');
    unlike($first->content, qr{href="/Step02"}, 'Linux Next does not link to lesson two');
    like($first->content, qr/upitnik/i, 'Linux Next explains the future requirement');
    for my $n (2 .. 9) {
        my $path = sprintf '/Step%02d', $n;
        for my $method ('GET', 'POST') {
            my $req = $method eq 'GET' ? GET("$path?questionnaire_passed=1", Cookie => $cookie) : POST($path, Cookie => $cookie, Content => 'questionnaire_passed=1');
            my $res = $cb->($req);
            is($res->code, 302, "$method $path remains blocked after chess");
            like($res->header('Location') // '', qr{/$}, "$method $path returns to the index");
            unlike($res->content, qr{class="academy"}, "$method $path does not serve lesson content");
        }
        my $head = $cb->(HEAD $path, Cookie => $cookie);
        isnt($head->code, 200, "HEAD $path cannot expose the locked lesson");
    }
    for my $path ('/Step10', '/Step11', '/tmux', '/lynx') {
        isnt($cb->(GET $path, Cookie => $cookie)->code, 200, "$path has no unlocked future lesson");
    }
    is($cb->(GET '/views/Step02.tt', Cookie => $cookie)->code, 404, 'template is not available as a static bypass');
};
done_testing;
