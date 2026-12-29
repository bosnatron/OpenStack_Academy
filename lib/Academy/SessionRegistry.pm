package Academy::SessionRegistry;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::SessionGuard;
use Digest::SHA qw(sha256_hex);

# Internal only: IDs must come from Dancer's server-side session, rotated on
# authentication. Context must come from the verified authentication adapter.
# Neither value may be accepted as an HTTP body/query parameter. Callback code
# must use this same SQLite handle and must not publish external side effects.
sub new {
    my ($class,%args)=@_;
    my $self=$class->SUPER::new(%args);
    $self->{guard}=Academy::SessionGuard->new(%args);
    return $self;
}
sub _digest {
    my ($id)=@_;
    croak 'session unavailable' unless defined($id) && !ref($id) && $id =~ /\A[A-Za-z0-9_~\-]{16,256}\z/;
    return sha256_hex($id);
}
sub register {
    my ($self,%args)=@_;
    my $digest=_digest($args{session_id});
    return $self->_transaction(sub {
        my $ctx=$self->{guard}->_check_in_transaction(session=>$args{context});
        my $original=$args{context};
        $self->{dbh}->do(q{INSERT INTO academy_authenticated_sessions(id_digest,account_id,generation,issued_at,last_seen) VALUES(?,?,?,?,?)},
          undef,$digest,$ctx->{account_id},$original->{generation},$original->{issued_at},$ctx->{last_seen});
        return 1;
    });
}
sub perform {
    my ($self,%args)=@_;
    my $digest=_digest($args{session_id});my $action=$args{action};
    croak 'action required' unless ref($action) eq 'CODE';
    return $self->_transaction(sub {
        my $row=$self->{dbh}->selectrow_hashref(q{SELECT account_id,generation,issued_at,last_seen FROM academy_authenticated_sessions WHERE id_digest=? AND revoked=0},undef,$digest);
        croak 'session unavailable' unless $row;
        my $ctx=$self->{guard}->_check_in_transaction(session=>$row,role=>$args{role});
        $self->{dbh}->do('UPDATE academy_authenticated_sessions SET last_seen=? WHERE id_digest=? AND revoked=0',undef,$ctx->{last_seen},$digest);
        my $session={%$row,last_seen=>$ctx->{last_seen}};
        return $action->($session);
    });
}
sub revoke {
    my ($self,%args)=@_;
    my $digest=_digest($args{session_id});
    return $self->_transaction(sub {
        $self->{dbh}->do('UPDATE academy_authenticated_sessions SET revoked=1 WHERE id_digest=?',undef,$digest);
        return 1;
    });
}
1;
