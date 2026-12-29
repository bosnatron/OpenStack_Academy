#!/usr/bin/env perl
use strict;
use warnings;
use Mojolicious::Lite;
use Crypt::JWT qw(encode_jwt);
use Digest::SHA qw(sha256);
use MIME::Base64 qw(encode_base64url);

get '/wellknown' => sub {
    my $c=shift;
    $c->render(json=>{issuer=>'https://fixture.invalid',authorization_endpoint=>'/authorize',token_endpoint=>'/token',jwks_uri=>'/jwks'});
};
get '/jwks' => sub {
    my $c=shift;
    $c->render(json=>{keys=>[{kid=>'fixture-key',kty=>'oct',k=>encode_base64url($main::OIDC_FIXTURE{key})}]});
};
post '/token' => sub {
    my $c=shift;
    my ($client,$secret)=split(':',$c->req->url->to_abs->userinfo // '');
    my $verifier=$c->param('code_verifier') // '';
    my $valid=($client eq 'fixture-client' && $secret eq 'fictional-provider-secret'
      && ($c->param('code') // '') eq 'fictional-code' && !$main::OIDC_FIXTURE{used}
      && encode_base64url(sha256($verifier)) eq ($main::OIDC_FIXTURE{challenge} // ''));
    return $c->render(status=>401,json=>{error=>'invalid_grant'}) unless $valid;
    $main::OIDC_FIXTURE{used}=1;$main::OIDC_FIXTURE{pkce_verified}=1;
    my $nonce=$main::OIDC_FIXTURE{bad_nonce} ? 'wrong-fictional-nonce' : $main::OIDC_FIXTURE{nonce};
    my $key=$main::OIDC_FIXTURE{bad_signature} ? 'wrong-fictional-signing-key' : $main::OIDC_FIXTURE{key};
    my $issuer=$main::OIDC_FIXTURE{bad_issuer} ? 'https://other.invalid' : 'https://fixture.invalid';
    my $audience=$main::OIDC_FIXTURE{bad_audience} ? 'other-client' : 'fixture-client';
    my $expires=$main::OIDC_FIXTURE{expired} ? time-3600 : time+300;
    my $jwt=encode_jwt(payload=>{iss=>$issuer,aud=>$audience,sub=>'fictional-subject',nonce=>$nonce,iat=>time-1,exp=>$expires,roles=>['administrator']},
      key=>$key,alg=>'HS256',extra_headers=>{kid=>'fixture-key'});
    $c->render(json=>{id_token=>$jwt,access_token=>'fictional-access',token_type=>'Bearer',expires_in=>300,scope=>'openid'});
};
app->start;
return app;
