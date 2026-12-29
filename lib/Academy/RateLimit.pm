package Academy::RateLimit;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Digest::SHA qw(hmac_sha256_hex);
use Encode qw(encode FB_CROAK);

# Internal, configurable fixed-window limiter. The trusted HTTP adapter must
# derive source addresses from its configured proxy boundary, apply this before
# expensive authentication, and return a non-enumerating response. No default
# production policy or secret is provided here.
sub new {
    my ($class,%args)=@_;
    my $self=$class->SUPER::new(%args);
    croak 'rate limit secret required' unless defined($args{secret}) && !ref($args{secret}) && length($args{secret})>=32;
    croak 'invalid clock' if exists($args{clock}) && ref($args{clock}) ne 'CODE';
    $self->{secret}=$args{secret};$self->{clock}=$args{clock} || sub {time};
    return $self;
}
sub consume {
    my ($self,%args)=@_;
    my $buckets=$args{buckets};
    croak 'rate limit configuration unavailable' unless ref($buckets) eq 'ARRAY' && @$buckets>=1 && @$buckets<=8;
    my $now=$self->{clock}->();
    croak 'rate limit clock unavailable' unless defined($now) && !ref($now) && $now =~ /\A[1-9][0-9]{0,11}\z/;
    my (@work,%seen);
    for my $b (@$buckets) {
        croak 'invalid rate limit' unless ref($b) eq 'HASH';
        my ($namespace,$value,$maximum,$window)=@$b{qw(namespace value maximum window)};
        croak 'invalid rate limit' unless defined($namespace) && !ref($namespace) && $namespace =~ /\A[a-z_]{1,32}\z/
          && defined($value) && !ref($value) && length($value)>=1 && length($value)<=1024
          && defined($maximum) && !ref($maximum) && $maximum =~ /\A[1-9][0-9]{0,8}\z/
          && defined($window) && !ref($window) && $window =~ /\A[1-9][0-9]{0,8}\z/;
        my $copy="$value";my $bytes=encode('UTF-8',$copy,FB_CROAK);
        my $digest=hmac_sha256_hex($namespace."\0".$bytes,$self->{secret});
        croak 'duplicate rate limit' if $seen{$digest}++;
        push @work,{digest=>$digest,maximum=>0+$maximum,window=>0+$window};
    }
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};
        # Bounded cleanup avoids keeping identifiers after their window; it is
        # not a substitute for upstream traffic controls or storage monitoring.
        $dbh->do(q{DELETE FROM academy_auth_rate_limits WHERE bucket_digest IN
          (SELECT bucket_digest FROM academy_auth_rate_limits WHERE expires_at<=? ORDER BY expires_at LIMIT 100)},undef,$now);
        for my $b (@work) {
            my $row=$dbh->selectrow_hashref('SELECT window_start,request_count FROM academy_auth_rate_limits WHERE bucket_digest=?',undef,$b->{digest});
            if (!$row || $now >= $row->{window_start}+$b->{window}) {$b->{start}=0+$now;$b->{count}=0}
            elsif ($now < $row->{window_start}) {return 0}
            else {$b->{start}=$row->{window_start};$b->{count}=$row->{request_count}}
            return 0 if $b->{count} >= $b->{maximum};
        }
        for my $b (@work) {
            $dbh->do(q{INSERT INTO academy_auth_rate_limits(bucket_digest,window_start,expires_at,request_count) VALUES(?,?,?,?)
              ON CONFLICT(bucket_digest) DO UPDATE SET window_start=excluded.window_start,expires_at=excluded.expires_at,request_count=excluded.request_count},
              undef,$b->{digest},$b->{start},$b->{start}+$b->{window},$b->{count}+1);
        }
        return 1;
    });
}
1;
