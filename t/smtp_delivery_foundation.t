use strict;
use warnings;
use Test::More;
use Config;
use File::Temp qw(tempdir);
use lib 't/fixtures';
use AcademyTestSMTP;
use Academy::SMTPDeliveryFactory;
my ($openssl)=grep {-f $_ && -x $_} map {"$_/openssl"} split /:/,($ENV{PATH} // '');
plan skip_all=>'local SMTP TLS fixture requires fork and openssl' unless $Config{d_fork} && $openssl;

# The only SMTP endpoint is a forked server bound to 127.0.0.1. All
# certificates, addresses, passwords and verification codes are fictional.
my $dir=tempdir(CLEANUP=>1);
my ($key,$cert)=AcademyTestSMTP::certificate($dir,$openssl,'localhost','localhost');my ($otherkey,$othercert)=AcademyTestSMTP::certificate($dir,$openssl,'other','other.invalid');
my %base=(from=>'sender@example.test',host=>'localhost',port=>12345,security=>'ssl',ca_file=>$cert,username=>'fictional-user',password=>'fictional-password',timeout=>5);
sub denied {my ($changes,$name)=@_;my %args=(%base,%$changes);ok(!eval {Academy::SMTPDeliveryFactory->create(%args);1},$name)}
denied({security=>'maybestarttls'},'opportunistic TLS downgrade is rejected');
denied({security=>'none'},'plaintext SMTP is rejected');
denied({ca_file=>"$dir/missing"},'unavailable CA is rejected');
denied({host=>"localhost\r\nmalformed"},'malformed hostname is rejected');
denied({host=>'invalid-.example'},'invalid hostname label is rejected');
denied({ca_file=>'relative-ca.pem'},'relative CA path is rejected');
denied({port=>0},'invalid port is rejected');
denied({username=>''},'missing username is rejected');
denied({password=>''},'missing password is rejected');
denied({timeout=>0},'missing bounded timeout is rejected');
denied({from=>'not-an-email'},'invalid sender is rejected');
sub attempt {
    my (%args)=@_;my ($port,$pid,$read)=AcademyTestSMTP::fixture_server(%{$args{server}});
    my %config=(%base,port=>$port,%{$args{config} // {}});
    my $delivery=Academy::SMTPDeliveryFactory->create(%config);
    my $ok=eval {$delivery->send_challenge(to=>'receiver@example.test',token=>'a'x64,purpose=>'create_password',language=>'en');1};
    local $/;my $observed=<$read> // '';close $read;waitpid($pid,0);
    return ($ok ? 1 : 0,$observed);
}
my ($good,$got)=attempt(server=>{tls=>1,key=>$key,cert=>$cert,auth_ok=>1});
ok($good,'trusted TLS and fictional SMTP authentication succeed');is($got,'accepted-code','fictional receiver accepts the intended verification message');
my ($starttls,$starttls_observed)=attempt(server=>{starttls=>1,key=>$key,cert=>$cert,auth_ok=>1},config=>{security=>'starttls'});
ok($starttls,'trusted STARTTLS and fictional SMTP authentication succeed');is($starttls_observed,'accepted-code','STARTTLS receiver accepts the intended verification message');
my ($untrusted,$untrusted_observed)=attempt(server=>{tls=>1,key=>$key,cert=>$cert,auth_ok=>1},config=>{ca_file=>$othercert});
ok(!$untrusted,'untrusted certificate is rejected');isnt($untrusted_observed,'accepted-code','untrusted peer receives no verification message');
my ($wronghost,$wronghost_observed)=attempt(server=>{tls=>1,key=>$otherkey,cert=>$othercert,auth_ok=>1},config=>{ca_file=>$othercert});
ok(!$wronghost,'certificate for a different hostname is rejected');isnt($wronghost_observed,'accepted-code','wrong host receives no verification message');
my ($untrusted_starttls,$untrusted_starttls_observed)=attempt(server=>{starttls=>1,key=>$key,cert=>$cert,auth_ok=>1},config=>{security=>'starttls',ca_file=>$othercert});
ok(!$untrusted_starttls,'STARTTLS rejects an untrusted certificate');isnt($untrusted_starttls_observed,'accepted-code','untrusted STARTTLS peer receives no verification message');
my ($bad_auth,$bad_auth_observed)=attempt(server=>{tls=>1,key=>$key,cert=>$cert,auth_ok=>0});
ok(!$bad_auth,'failed authentication is rejected');isnt($bad_auth_observed,'accepted-code','unauthenticated peer receives no verification message');
my ($downgraded,$downgraded_observed)=attempt(server=>{tls=>0,auth_ok=>1},config=>{security=>'starttls'});
OK: {ok(!$downgraded,'missing STARTTLS is rejected');isnt($downgraded_observed,'accepted-code','plaintext server receives no verification message')}
done_testing;
