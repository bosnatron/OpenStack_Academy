package Academy::SMTPDeliveryFactory;
use strict;
use warnings;
use Carp qw(croak);
use Authen::SASL;
use IO::Socket::SSL ();
use File::Spec;
use Email::Sender::Transport::SMTP;
use Academy::VerificationDelivery;

# Explicit configuration only. Constructing this object does not connect or
# activate a mail provider. Credentials come from a trusted caller, not HTTP.
sub create {
    my ($class,%args)=@_;
    my %allowed=map {$_=>1} qw(from host port security ca_file username password timeout);
    croak 'mail configuration unavailable' if grep {!$allowed{$_}} keys %args;
    my ($host,$port,$security,$ca,$username,$password,$timeout)=@args{qw(host port security ca_file username password timeout)};
    croak 'mail configuration unavailable' unless defined($host) && !ref($host) && length($host)<=253
      && $host =~ /\A(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)*[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\z/;
    croak 'mail configuration unavailable' unless defined($port) && !ref($port) && $port =~ /\A[1-9][0-9]{0,4}\z/ && $port<=65535;
    croak 'mail configuration unavailable' unless defined($security) && !ref($security) && ($security eq 'ssl' || $security eq 'starttls');
    croak 'mail configuration unavailable' unless defined($ca) && !ref($ca) && File::Spec->file_name_is_absolute($ca) && -f $ca && -r $ca;
    croak 'mail configuration unavailable' unless defined($username) && !ref($username) && length($username)>=1 && length($username)<=1024 && $username !~ /[\x00-\x1f\x7f]/;
    croak 'mail configuration unavailable' unless defined($password) && !ref($password) && length($password)>=1 && length($password)<=4096 && $password !~ /[\x00\r\n]/;
    croak 'mail configuration unavailable' unless defined($timeout) && !ref($timeout) && $timeout =~ /\A[1-9][0-9]{0,2}\z/ && $timeout<=120;
    my $sasl=Authen::SASL->new(mechanism=>'PLAIN',callback=>{user=>$username,pass=>$password});
    my $transport=Email::Sender::Transport::SMTP->new(host=>$host,port=>0+$port,ssl=>$security,timeout=>0+$timeout,
      sasl_authenticator=>$sasl,ssl_options=>{SSL_verify_mode=>IO::Socket::SSL::SSL_VERIFY_PEER(),SSL_ca_file=>$ca,
      SSL_verifycn_scheme=>'smtp',SSL_verifycn_name=>$host,SSL_hostname=>$host});
    return Academy::VerificationDelivery->new(from=>$args{from},transport=>$transport);
}
1;
