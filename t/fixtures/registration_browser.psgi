# Test-only PSGI fixture: fictional delivery never leaves this process.
use strict;
use warnings;
use DBI;
use Plack::Util;
use Academy::RegistrationRoutes;
use Academy::RegistrationFlow;
use Academy::RateLimit;
{
    package FictionalBrowserDelivery;
    our $latest;
    sub new {bless {},shift}
    sub send_challenge {my ($self,%args)=@_;$latest=$args{token};return 1}
}
{
    package FictionalBrowserRoutes;
    use Dancer2 appname=>'Web';
    get '/__fixture/last-code' => sub {return $FictionalBrowserDelivery::latest // ''};
}
my $app=Plack::Util::load_psgi('bin/app.psgi');
my $path=$ENV{ACADEMY_FIXTURE_DB} or die 'fixture database required';
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
$db->do('PRAGMA foreign_keys=ON');
my $flow=Academy::RegistrationFlow->new(dbh=>$db,delivery=>FictionalBrowserDelivery->new,code_ttl=>300,on_delivery_failure=>sub {});
my $rate=Academy::RateLimit->new(dbh=>$db,secret=>'fictional-browser-rate-secret-0123456789');
Academy::RegistrationRoutes->install(flow=>$flow,rate=>$rate,policy=>{account_max=>10,source_max=>100,window=>60});
$app;
