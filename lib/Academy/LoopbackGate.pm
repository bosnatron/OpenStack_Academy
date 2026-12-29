package Academy::LoopbackGate;
use strict;
use warnings;
use Carp qw(croak);

# Local development only: never trust forwarded address or host headers.
# This does not replace TLS or proxy configuration for a deployed service.
sub wrap {
    my ($class,$app)=@_;
    croak 'application required' unless ref($app) eq 'CODE';
    return sub {
        my ($env)=@_;
        my $remote=$env->{REMOTE_ADDR} // '';
        my $host=$env->{HTTP_HOST} // '';
        return [403,['Content-Type'=>'text/plain','Cache-Control'=>'no-store'],['Local access only']]
          unless ($remote eq '127.0.0.1' || $remote eq '::1')
            && $host =~ /\A(?:localhost|127\.0\.0\.1|\[::1\])(?::[0-9]{1,5})?\z/i;
        return $app->($env);
    };
}
1;
