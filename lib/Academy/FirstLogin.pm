package Academy::FirstLogin;
use strict;
use warnings;
use Academy::Storage qw(valid_id);

# Called inside the same transaction as authentication and session registration.
# Record all successful logins, but show the message only on a learner login.
sub record {
    my ($class,%args)=@_;
    my $dbh=$args{dbh}; my $account=valid_id($args{account_id});
    my $inserted=$dbh->do('INSERT OR IGNORE INTO academy_learner_first_login(account_id) VALUES(?)',undef,$account);
    return 0 unless $inserted && $inserted ne '0E0' && $args{learner_login};
    return $dbh->selectrow_array(q{SELECT 1 FROM academy_account_roles WHERE account_id=? AND role='learner' AND status='active'},undef,$account) ? 1 : 0;
}
1;
