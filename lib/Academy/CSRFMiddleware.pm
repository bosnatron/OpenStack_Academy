package Academy::CSRFMiddleware;
use strict;
use warnings;
use parent 'Plack::Middleware::XSRFBlock';
use Crypt::URandom ();
use Digest::SHA qw(hmac_sha1_hex);

# Retain the established middleware's cookie and request validation while
# drawing new token values from the operating system's random source.
sub generate_token {
    my ($self,$request,$env,$res)=@_;
    my $token=$request->cookies->{$self->cookie_name};
    return $token if defined($token) && $token =~ /\A[0-9a-f]{64}--[0-9a-f]{40}\z/
      && !$self->invalid_signature($token) && !$self->token_per_request->($self,$request,$env);
    my $bytes=Crypt::URandom::urandom(32);
    die 'secure CSRF token generation unavailable' unless defined($bytes) && length($bytes)==32;
    $token=unpack('H*',$bytes);
    my $secret=$self->secret;
    die 'CSRF signing secret required' unless defined($secret) && length($secret)>=32;
    return $token.'--'.hmac_sha1_hex($token,$secret);
}
1;
