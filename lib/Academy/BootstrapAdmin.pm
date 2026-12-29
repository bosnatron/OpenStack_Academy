package Academy::BootstrapAdmin;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id);

# Offline operator-only service. It must never be exposed as a web route.
# OS/database permissions are the authority for the initial provisioning.
sub provision_first {
    my ($self,%args)=@_;
    my $account=valid_id($args{account_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};
        my ($existing)=$dbh->selectrow_array(q{SELECT COUNT(*) FROM academy_account_roles WHERE role='administrator' AND status='active'});
        croak 'administrator already exists' if $existing;
        my ($eligible)=$dbh->selectrow_array('SELECT 1 FROM academy_accounts WHERE id=? AND active=1 AND identity_verified=1',undef,$account);
        croak 'account unavailable' unless $eligible;
        $dbh->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(?,'administrator','active')
          ON CONFLICT(account_id,role) DO UPDATE SET status='active'},undef,$account);
        $dbh->do(q{INSERT INTO academy_admin_audit(actor_id,action,target_id) VALUES(?,'administrator_bootstrap',?)},undef,$account,$account);
        return 1;
    });
}
1;
