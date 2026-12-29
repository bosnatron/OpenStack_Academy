package Academy::CSRF;
use strict;
use warnings;
use Carp qw(croak);
use Plack::Builder;

# Internal wrapper; production must provide a private, stable secret and HTTPS.
# Local HTTP mode is only for the loopback developer/test environment.
sub wrap {
    my ($class,$app,%args)=@_;
    croak 'application required' unless ref($app) eq 'CODE';
    my $secret=$args{secret};
    croak 'CSRF secret required' unless defined($secret) && !ref($secret) && length($secret)>=32;
    my $secure=$args{secure};
    croak 'explicit secure mode required' unless defined($secure) && !ref($secure) && $secure =~ /\A[01]\z/;
    my $cookie=$secure ? '__Host-AcademyCSRF' : 'AcademyLocalCSRF';
    # A protected route can require this PSGI-only marker. It is set only
    # after the middleware has allowed the request; an HTTP header cannot
    # provide this key. It does not replace authorization or TLS.
    my $guarded=sub {
        my ($env)=@_;
        local $env->{'academy.csrf_checked'}=1;
        return $app->($env);
    };
    return builder {
        enable '+Academy::CSRFQueryGate';
        enable '+Academy::CSRFMiddleware',secret=>$secret,cookie_name=>$cookie,header_name=>'X-CSRF-Token',
          meta_tag=>'csrf-token',cookie_is_session_cookie=>1,
          cookie_options=>{httponly=>1,secure=>$secure,samesite=>'Lax'},
          http_method_regex=>qr/\A(?!(?:GET|HEAD|OPTIONS)\z).+\z/i;
        $guarded;
    };
}
1;
