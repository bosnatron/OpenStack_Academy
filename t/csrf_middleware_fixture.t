use strict;
use warnings;
use Test::More;
use Plack::Builder;
use Plack::Test;
use HTTP::Request::Common;
use Academy::CSRF;

# Fictional local fixture; no application route or live secret is configured.
my $inner=sub {my $env=shift;return [200,['Content-Type'=>'text/html'],['<html><head></head><body><form method="post" action="/write"><button>Go</button></form></body></html>']]};
my $app=Academy::CSRF->wrap($inner,secret=>'fictional-fixture-only-secret-0123456789',secure=>0);
ok(!eval {Academy::CSRF->wrap($inner,secure=>1);1},'missing secret fails closed');
ok(!eval {Academy::CSRF->wrap($inner,secret=>'short',secure=>1);1},'short secret fails closed');
test_psgi app=>$app,client=>sub {
    my ($cb)=@_;
    my $get=$cb->(GET 'http://localhost/');
    my ($token)=$get->content =~ /<meta name="csrf-token" content="([^"]+)"/;
    my ($cookie)=split /;/,($get->header('Set-Cookie') // '');
    ok($token && $cookie,'fixture provides a token and cookie');
    like($get->header('Set-Cookie') // '',qr/HttpOnly/i,'CSRF cookie is HttpOnly');
    is($cb->(POST 'http://localhost/write',Cookie=>$cookie,Content=>[])->code,403,'missing POST token rejected');
    is($cb->(POST 'http://localhost/write',Cookie=>$cookie,'X-CSRF-Token'=>'wrong',Content=>[])->code,403,'incorrect token rejected');
    is($cb->(POST 'http://localhost/write',Cookie=>$cookie,'X-CSRF-Token'=>$token,Content=>[])->code,200,'valid header token accepted');
    is($cb->(POST 'http://localhost/write',Cookie=>$cookie,Content=>[xsrf_token=>$token])->code,200,'valid form token accepted');
    for my $method (qw(PUT PATCH DELETE REPORT CUSTOM-1)) {
        my $req=HTTP::Request->new($method=>'http://localhost/write');$req->header(Cookie=>$cookie);
        is($cb->($req)->code,403,"missing token rejected for $method");
    }
    is($cb->(POST "http://localhost/write?xsrf_token=$token",Cookie=>$cookie,Content=>[])->code,403,'token is not accepted from a URL query');
    is($cb->(POST "http://localhost/write?xsrf_token=$token",Cookie=>$cookie,'X-CSRF-Token'=>$token,Content=>[])->code,403,'query token is rejected even with a valid header');
    is($cb->(POST "http://localhost/write?xsrf%5ftoken=$token",Cookie=>$cookie,'X-CSRF-Token'=>$token,Content=>[])->code,403,'encoded query parameter is rejected');
    is($cb->(POST 'http://localhost/write?xsrf_token=',Cookie=>$cookie,'X-CSRF-Token'=>$token,Content=>[])->code,403,'empty query parameter is rejected');
    is($cb->(POST 'http://localhost/write',Cookie=>'AcademyLocalCSRF=fictional--forged','X-CSRF-Token'=>'fictional--forged',Content=>[])->code,403,'matching forged cookie and header do not pass the signature check');
};
my $https=Academy::CSRF->wrap($inner,secret=>'fictional-fixture-only-secret-0123456789',secure=>1);
test_psgi app=>$https,client=>sub {my ($cb)=@_;my $r=$cb->(GET 'https://localhost/');my $cookie=$r->header('Set-Cookie') // '';
    like($cookie,qr/^__Host-AcademyCSRF=/,'HTTPS cookie uses host-only prefix');
    like($cookie,qr/\bsecure\b/i,'HTTPS cookie is Secure');
    like($cookie,qr/SameSite=Lax/i,'HTTPS cookie is SameSite Lax');
    unlike($cookie,qr/\bdomain=/i,'HTTPS cookie has no Domain attribute');
};
my $marker_app=sub {my $env=shift;return [$env->{'academy.csrf_checked'} ? 200 : 500,['Content-Type'=>'text/html'],['<html><head></head><body></body></html>']]};
my $marker_wrapped=Academy::CSRF->wrap($marker_app,secret=>'fictional-fixture-only-secret-0123456789',secure=>0);
test_psgi app=>$marker_wrapped,client=>sub {
    my ($cb)=@_;my $r=$cb->(GET 'http://localhost/');
    is($r->code,200,'wrapped application receives internal CSRF marker');
    my ($token)=$r->content =~ /<meta name="csrf-token" content="([^"]+)"/;
    my ($cookie)=split /;/,($r->header('Set-Cookie') // '');
    is($cb->(POST 'http://localhost/write',Cookie=>$cookie,Content=>[])->code,403,'marker is not provided to a rejected unsafe request');
    is($cb->(POST 'http://localhost/write',Cookie=>$cookie,'X-CSRF-Token'=>$token,Content=>[])->code,200,'valid unsafe request reaches marked application');
};
is($marker_app->({})->[0],500,'direct application call does not receive the CSRF marker');
done_testing;
