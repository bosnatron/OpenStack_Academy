package Academy::VerificationDelivery;
use strict;
use warnings;
use utf8;
use Carp qw(croak);
use Scalar::Util qw(blessed);
use Email::MIME;
use Email::Sender::Simple qw(sendmail);
use Academy::EmailAddress qw(valid_email);

# No default transport: the application must explicitly configure one.
# Never log the message or return the code to an HTTP response.
sub new {
    my ($class,%args)=@_;
    croak 'sender unavailable' unless valid_email($args{from});
    croak 'transport unavailable' unless blessed($args{transport}) && $args{transport}->can('send');
    return bless {from=>$args{from},transport=>$args{transport}},$class;
}
sub send_challenge {
    my ($self,%args)=@_;
    my ($to,$token,$purpose,$lang)=@args{qw(to token purpose language)};
    croak 'delivery unavailable' unless valid_email($to) && defined($token) && !ref($token) && $token =~ /\A[0-9a-f]{64}\z/;
    croak 'delivery unavailable' unless defined($purpose) && !ref($purpose) && $purpose =~ /\A(?:create_password|reset_password)\z/;
    croak 'delivery unavailable' unless defined($lang) && !ref($lang) && ($lang eq 'bs' || $lang eq 'en');
    my ($subject,$body)=$lang eq 'bs'
      ? ('PerlAcademy: jednokratna potvrda',"Vaš jednokratni kod za potvrdu:\n\n$token\n\nAko niste zatražili ovaj kod, zanemarite ovu poruku.\n")
      : ('PerlAcademy: one-time verification',"Your one-time verification code:\n\n$token\n\nIf you did not request this code, ignore this message.\n");
    my $mail=Email::MIME->create(header_str=>[From=>$self->{from},To=>$to,Subject=>$subject],
      attributes=>{content_type=>'text/plain',charset=>'UTF-8',encoding=>'quoted-printable'},body_str=>$body);
    sendmail($mail,{transport=>$self->{transport}});
    return 1;
}
1;
