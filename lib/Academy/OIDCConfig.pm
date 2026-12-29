package Academy::OIDCConfig;
use strict;
use warnings;
use Carp qw(croak);
use URI;

# Trusted deployment configuration only. No provider is configured here.
sub prepare {
    my ($class,$config,$secret)=@_;
    croak 'OIDC unavailable' unless ref($config) eq 'HASH' && ($config->{log} // '') eq 'error';
    my $all=$config->{plugins}{OIDC}{provider};
    croak 'OIDC unavailable' unless ref($all) eq 'HASH' && keys(%$all)==1 && ref($all->{academy}) eq 'HASH';
    my $provider=$all->{academy};
    croak 'OIDC unavailable' if exists($provider->{secret}) || $provider->{signin_redirect_path} || $provider->{logout_redirect_path};
    croak 'OIDC unavailable' unless defined($secret) && !ref($secret) && length($secret)>=1 && length($secret)<=4096;
    croak 'OIDC unavailable' unless defined($provider->{id}) && !ref($provider->{id}) && length($provider->{id})>=1 && length($provider->{id})<=1024;
    croak 'OIDC unavailable' unless ($provider->{use_pkce} // '') eq '1' && ($provider->{pkce_code_challenge_method} // '') eq 'S256'
      && ($provider->{token_endpoint_grant_type} // '') eq 'authorization_code' && ($provider->{store_mode} // '') eq 'stash'
      && defined($provider->{scope}) && !ref($provider->{scope}) && grep {$_ eq 'openid'} split /\s+/,$provider->{scope};
    my $issuer=URI->new($provider->{issuer} // '');my $discovery=URI->new($provider->{well_known_url} // '');
    for my $uri ($issuer,$discovery) {
        croak 'OIDC unavailable' unless lc($uri->scheme // '') eq 'https' && $uri->can('host') && defined($uri->host) && length($uri->host)
          && !defined($uri->userinfo) && !defined($uri->query) && !defined($uri->fragment);
    }
    croak 'OIDC unavailable' unless lc($issuer->host) eq lc($discovery->host) && $issuer->port == $discovery->port;
    my $origin=URI->new($config->{canonical_site_url} // '');my $scheme=lc($origin->scheme // '');
    croak 'OIDC unavailable' unless $origin->can('host') && defined($origin->host) && length($origin->host)
      && !defined($origin->userinfo) && !defined($origin->query) && !defined($origin->fragment)
      && (($origin->path // '') eq '' || $origin->path eq '/');
    my $loopback=$scheme eq 'http' && ($ENV{PERLACADEMY_CSRF_SECURE} // '') eq '0'
      && (lc($origin->host) eq 'localhost' || $origin->host eq '127.0.0.1');
    croak 'OIDC unavailable' unless $scheme eq 'https' || $loopback;
    my $base=$origin->as_string;$base =~ s!/$!!;
    $provider->{secret}=$secret;
    return {issuer=>$provider->{issuer},redirect_uri=>$base.'/academy/oidc/callback'};
}
1;
