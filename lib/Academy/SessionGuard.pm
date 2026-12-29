package Academy::SessionGuard;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_active_role);

# Only consume trusted server-side Dancer session data. This guard does not
# create a session, perform login, rotate IDs or implement logout. The caller
# must write returned last_seen through the session engine after authorization.
sub new {
    my ($class,%args)=@_;
    my $self=$class->SUPER::new(%args);
    for my $key (qw(max_age idle_timeout)) {
        my $v=$args{$key};
        croak 'session limits required' unless defined($v) && !ref($v) && $v =~ /\A[1-9][0-9]{0,8}\z/;
        $self->{$key}=0+$v;
    }
    croak 'invalid clock' if exists($args{clock}) && ref($args{clock}) ne 'CODE';
    $self->{clock}=$args{clock} || sub { time };
    return $self;
}
sub _check_in_transaction {
    my ($self,%args)=@_;
    my $s=$args{session};
    croak 'session unavailable' unless ref($s) eq 'HASH';
    my $id=valid_id($s->{account_id});
    for my $key (qw(generation issued_at last_seen)) {
        my $v=$s->{$key};
        croak 'session unavailable' unless defined($v) && !ref($v) && $v =~ /\A(?:0|[1-9][0-9]{0,11})\z/;
    }
    my $now=$self->{clock}->();
    croak 'session unavailable' unless defined($now) && !ref($now) && $now =~ /\A[1-9][0-9]{0,11}\z/;
    croak 'session unavailable' if $s->{issued_at}>$now || $s->{last_seen}>$now || $s->{last_seen}<$s->{issued_at};
    croak 'session unavailable' if $now >= $s->{issued_at}+$self->{max_age} || $now >= $s->{last_seen}+$self->{idle_timeout};
    my $dbh=$self->{dbh};
    my $account=$dbh->selectrow_hashref('SELECT active,identity_verified,auth_generation FROM academy_accounts WHERE id=?',undef,$id);
    croak 'session unavailable' unless $account && $account->{active} && $account->{identity_verified} && $account->{auth_generation} == $s->{generation};
    require_active_role($dbh,$id,$args{role}) if defined $args{role};
    return {account_id=>$id,last_seen=>0+$now};
}
sub require_session {
    my ($self,%args)=@_;
    return $self->_transaction(sub {return $self->_check_in_transaction(%args)});
}
sub perform {
    my ($self,%args)=@_;
    my $action=delete $args{action};
    croak 'action required' unless ref($action) eq 'CODE';
    return $self->_transaction(sub {
        my $context=$self->_check_in_transaction(%args);
        # The trusted callback must use this same SQLite connection and the
        # supplied account_id, and must not publish external effects here.
        return $action->($context);
    });
}
1;
