package Academy::LocalAuth;
use strict;
use warnings;
use Carp qw(croak);
use Crypt::URandom qw(urandom);
use Academy::Password ();
my $dummy_hash;

# Internal adapter around Auth::Extensible's authenticate_user. The callback
# is application code, never a request parameter. It does not create, rotate
# or persist a Dancer session and must not be exposed as a standalone API.
sub new {
    my ($class,%args)=@_;
    croak 'database required' unless $args{dbh} && $args{dbh}->{RaiseError};
    croak 'authentication callback required' unless ref($args{authenticate}) eq 'CODE';
    croak 'invalid clock' if exists($args{clock}) && ref($args{clock}) ne 'CODE';
    unless (defined $dummy_hash) {
        my $random=urandom(32);
        croak 'random source unavailable' unless defined($random) && length($random)==32;
        $dummy_hash=Academy::Password::hash_password(unpack('H*',$random));
    }
    return bless {dbh=>$args{dbh},authenticate=>$args{authenticate},clock=>$args{clock} || sub {time}},$class;
}
sub authenticate {
    my ($self,%args)=@_;
    my ($username,$password)=@args{qw(username password)};
    return unless defined($username) && !ref($username) && length($username)>0 && length($username)<=100;
    return unless defined($password) && !ref($password) && length($password)>0 && length($password)<=1024;
    my $sql=q{SELECT a.id,a.active,a.identity_verified,a.auth_generation,i.enabled,i.password_hash
      FROM academy_local_identities i JOIN academy_accounts a ON a.id=i.account_id WHERE i.username=?};
    my $before=$self->{dbh}->selectrow_hashref($sql,undef,$username);
    unless ($before && $before->{active} && $before->{identity_verified} && $before->{enabled}
        && defined($before->{password_hash}) && $before->{password_hash} =~ /\A\$argon2id\$v=19\$/) {
        Academy::Password::verify_password($dummy_hash,$password);
        return;
    }
    my $matched=eval {$self->{authenticate}->($username,$password)};
    return unless $matched;
    my $after=$self->{dbh}->selectrow_hashref($sql,undef,$username);
    return unless $after && $after->{id}==$before->{id} && $after->{active} && $after->{identity_verified}
      && $after->{enabled} && $after->{auth_generation}==$before->{auth_generation};
    my $now=$self->{clock}->();
    croak 'invalid clock' unless defined($now) && !ref($now) && $now =~ /\A[1-9][0-9]{0,11}\z/;
    return {account_id=>$before->{id},generation=>$before->{auth_generation},issued_at=>0+$now,last_seen=>0+$now};
}
1;
