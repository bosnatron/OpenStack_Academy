package Academy::CSRFQueryGate;
use strict;
use warnings;
use parent 'Plack::Middleware';
use Plack::Request;
sub call {
    my ($self,$env)=@_;
    my $request=Plack::Request->new($env);
    my @query_tokens=$request->query_parameters->get_all('xsrf_token');
    if (@query_tokens) {
        my $body='Forbidden';return [403,['Content-Type'=>'text/plain','Content-Length'=>length($body)],[$body]];
    }
    return $self->app->($env);
}
1;
