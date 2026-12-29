use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use Cwd qw(getcwd);

my $dir=tempdir(CLEANUP=>1);my $root=getcwd();
open my $config,'>',"$dir/config.yml" or die $!;
print $config "appname: Web\nappdir: '$root'\ncanonical_site_url: 'https://www.example.test'\nsession: Simple\n";
close $config;
sub child {
    my ($enabled,$source)=@_;
    local $ENV{DANCER_CONFDIR}=$dir;
    local $ENV{PERLACADEMY_FOUNDATION_MODE};
    if ($enabled) {$ENV{PERLACADEMY_FOUNDATION_MODE}='1'} else {delete $ENV{PERLACADEMY_FOUNDATION_MODE}}
    open my $process,'-|',$^X,'-Ilib','-e',$source or die $!;
    local $/;my $output=<$process> // '';close $process;return ($output,$? >> 8);
}
my ($output,$exit)=child(0,q{use Web;use Plack::Test;use HTTP::Request::Common;my $t=Plack::Test->create(Web->to_app);print $t->request(GET '/academy/api/progress')->code;});
is($exit,0,'ordinary startup still works without the opt-in');
is($output,'404','foundation routes are absent by default');
($output,$exit)=child(1,q{use Web;print 'unexpected success';});
ok($exit!=0,'opt-in startup fails closed without DBIC session configuration');
unlike($output,qr/unexpected success/,'invalid configuration never enables the route');
done_testing;
