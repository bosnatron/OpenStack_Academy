use strict;
use warnings;
use Test::More;
use Academy::LoopbackGate;
my $calls=0;
my $app=Academy::LoopbackGate->wrap(sub {$calls++;return [200,['Content-Type'=>'text/plain'],['ok']]});
for my $case (
    ['127.0.0.1','localhost:5001',200],
    ['::1','[::1]:5001',200],
    ['127.0.0.1','127.0.0.1',200],
    ['192.0.2.1','localhost:5001',403],
    ['127.0.0.1','example.test',403],
    ['127.0.0.1','localhost.evil.test',403],
    ['127.0.0.1','',403],
) {
    my ($remote,$host,$expected)=@$case;
    my $response=$app->({REMOTE_ADDR=>$remote,HTTP_HOST=>$host,HTTP_X_FORWARDED_FOR=>'127.0.0.1',HTTP_X_FORWARDED_HOST=>'localhost'});
    is($response->[0],$expected,"loopback restriction for $remote and $host");
}
is($calls,3,'denied requests never reach the application');
done_testing;
