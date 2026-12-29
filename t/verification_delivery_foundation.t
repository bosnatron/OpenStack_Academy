use strict;
use warnings;
use utf8;
use Test::More;
use Email::Sender::Transport::Test;
use Email::Sender::Failure;
use Academy::VerificationDelivery;
{
    package FictionalFailureTransport;
    use Moo;
    extends 'Email::Sender::Transport::Test';
    sub delivery_failure {return Email::Sender::Failure->new({message=>'fictional failure'})}
}
my $transport=Email::Sender::Transport::Test->new;
my $delivery=Academy::VerificationDelivery->new(from=>'academy@example.test',transport=>$transport);
my $token='a' x 64;
ok($delivery->send_challenge(to=>'learner@example.test',token=>$token,purpose=>'create_password',language=>'bs'),'fictional Bosnian message is delivered in memory');
is($transport->delivery_count,1,'one message reached the test transport');
my @messages=$transport->deliveries;my $mail=$messages[0]{email}->object;
is($mail->header_str('To'),'learner@example.test','message targets the intended contact');
like($mail->body_str,qr/\Q$token\E/,'one-time code is included in the message body');
unlike($mail->body_str,qr{https?://},'message does not place the code in a URL');
ok($delivery->send_challenge(to=>'learner@example.test',token=>$token,purpose=>'reset_password',language=>'en'),'fictional English reset message is delivered in memory');
my $ok=eval {Academy::VerificationDelivery->new(from=>'academy@example.test');1};ok(!$ok,'missing transport cannot fall back to live delivery');
$ok=eval {$delivery->send_challenge(to=>'attacker@example.test'."\n".'Bcc:other@example.test',token=>$token,purpose=>'create_password',language=>'en');1};ok(!$ok,'header-control characters in recipient are rejected');
$ok=eval {$delivery->send_challenge(to=>'learner@example.test',token=>'not-a-code',purpose=>'create_password',language=>'en');1};ok(!$ok,'invalid code is rejected');
is($transport->delivery_count,2,'invalid requests do not send messages');
my $failed=Academy::VerificationDelivery->new(from=>'academy@example.test',transport=>FictionalFailureTransport->new);
$ok=eval {$failed->send_challenge(to=>'learner@example.test',token=>$token,purpose=>'reset_password',language=>'en');1};ok(!$ok,'transport failure is not reported as successful delivery');
done_testing;
