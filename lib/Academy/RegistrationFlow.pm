package Academy::RegistrationFlow;
use strict;
use warnings;
use Carp qw(croak);
use Scalar::Util qw(blessed);
use Academy::Storage qw(valid_id);
use Academy::Verification;

# Trusted internal flow: callers must rate-limit and map every successful
# request to the same public response. Delivery happens after the database
# transaction; a failed or uncertain send leaves a retryable pending account.
# No transport is selected or activated here.
sub new {
    my ($class,%args)=@_;
    my $delivery=$args{delivery};
    croak 'delivery required' unless blessed($delivery) && $delivery->can('send_challenge');
    my $ttl=valid_id($args{code_ttl});
    croak 'invalid clock' if exists($args{clock}) && ref($args{clock}) ne 'CODE';
    croak 'failure reporter required' unless ref($args{on_delivery_failure}) eq 'CODE';
    return bless {verification=>Academy::Verification->new(dbh=>$args{dbh}),delivery=>$delivery,ttl=>$ttl,
      clock=>$args{clock} || sub {time},on_delivery_failure=>$args{on_delivery_failure}},$class;
}
sub _language {
    my ($language)=@_;
    croak 'invalid language' unless defined($language) && !ref($language) && ($language eq 'bs' || $language eq 'en');
    return $language;
}
sub _expires {
    my ($self)=@_;my $now=valid_id($self->{clock}->());
    return valid_id($now+$self->{ttl});
}
sub _deliver {
    my ($self,$prepared,$purpose,$language)=@_;
    return unless $prepared;
    my $sent=eval {$self->{delivery}->send_challenge(to=>$prepared->{delivery_email},token=>$prepared->{verification_token},purpose=>$purpose,language=>$language)};
    unless ($sent) {
        my $reported=eval {$self->{on_delivery_failure}->($purpose);1};
        warn "Delivery failure reporting unavailable\n" unless $reported;
    }
    return;
}
sub request_registration {
    my ($self,%args)=@_;
    my $language=_language($args{language});
    my $prepared=$self->{verification}->register_or_reissue(username=>$args{username},contact_email=>$args{contact_email},expires_at=>$self->_expires);
    $self->_deliver($prepared,'create_password',$language);
    return 1;
}
sub request_reset {
    my ($self,%args)=@_;
    my $language=_language($args{language});
    my $prepared=$self->{verification}->issue_reset_for_contact(contact_email=>$args{contact_email},expires_at=>$self->_expires);
    $self->_deliver($prepared,'reset_password',$language);
    return 1;
}
sub complete {
    my ($self,%args)=@_;
    return $self->{verification}->consume_and_set_password(token=>$args{token},new_password=>$args{new_password});
}
1;
