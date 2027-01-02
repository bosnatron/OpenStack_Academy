package Web;
use strict;
use warnings;
use Dancer2;
use JSON::PP ();
use Academy::ChessChallenge;
our $VERSION = '0.2.0';
die 'OIDC requires explicit foundation and local-auth modes'
  if ($ENV{PERLACADEMY_OIDC_MODE} // '') eq '1' && (($ENV{PERLACADEMY_FOUNDATION_MODE} // '') ne '1' || ($ENV{PERLACADEMY_LOCAL_AUTH_MODE} // '') ne '1');
die 'registration requires explicit foundation and local-auth modes'
  if ($ENV{PERLACADEMY_REGISTRATION_MODE} // '') eq '1' && (($ENV{PERLACADEMY_FOUNDATION_MODE} // '') ne '1' || ($ENV{PERLACADEMY_LOCAL_AUTH_MODE} // '') ne '1');

# In HTTPS foundation mode the session cookie must be Secure even if the
# deployment omitted or explicitly disabled that setting. Loopback HTTP mode
# remains separate and is restricted by the existing loopback middleware.
if (($ENV{PERLACADEMY_FOUNDATION_MODE} // '') eq '1' && ($ENV{PERLACADEMY_CSRF_SECURE} // '') eq '1') {
    config->{engines}{session}{DBIC}{is_secure} = 1;
}

my $challenge = Academy::ChessChallenge->new(
    catalog_path => path(config->{appdir}, 'public', 'data', 'mate-in-three.json'),
);

hook before_template_render => sub {
    my ($tokens)=@_;
    if (session('academy_first_login_wisdom')) {
        $tokens->{academy_first_login_wisdom}=1;
        session academy_first_login_wisdom => 0;
    }
    if (ceo_preview_authorized()) {
        response_header 'Cache-Control' => 'no-store';
        $tokens->{ceo_dashboard_access}=1;
        $tokens->{admin_authenticated}=1;
    }
};

get '/academy/api/ceo-dashboard' => sub {
    response_header 'Cache-Control' => 'no-store';
    unless (ceo_preview_authorized()) { status 403; return ''; }
    return 'ok';
};

get '/' => sub {
    my $enabled=foundation_auth_enabled();
    my $admin_authenticated=$enabled ? Academy::ApiRoutes->administrator_authorized(session->id) : 0;
    my $ceo_access=$admin_authenticated ? Academy::ApiRoutes->administrator_ceo_authorized(session->id) : 0;
    my $authenticated=$enabled ? Academy::ApiRoutes->learner_signed_in(session->id) : 0;
    my $professor_access=$enabled ? Academy::ApiRoutes->professor_authorized(session->id) : 0;
    my $unlocked = session('academy_unlocked') || $ceo_access ? 1 : 0;
    my $next=$ceo_access ? '/academy/admin/preview/1' : ($unlocked ? '/Step01' : undef);
    my $lesson_available=foundation_auth_enabled() ? 0 : 1;
    my $registration_available=$INC{'Academy/RegistrationRoutes.pm'} && Academy::RegistrationRoutes->enabled;
    if ($unlocked && $enabled && !$ceo_access) {
        $lesson_available=$authenticated && Academy::ApiRoutes->learner_authorized(session->id);
        $next='/academy/sign-in' unless $authenticated;
        $next='/academy/waiting' if $authenticated && !$lesson_available;
    }
    template 'index', { unlocked => $unlocked,
        canonical_url => config->{canonical_site_url} . '/',
        admin_access => foundation_auth_enabled(),
        authenticated => $authenticated,
        admin_authenticated => $admin_authenticated,
        signed_in => ($authenticated || $admin_authenticated || $professor_access),
        ceo_access => $ceo_access,
        lesson_available => $lesson_available,
        registration_available => $registration_available,
        professor_access => $professor_access,
        next_page => $next };
};

get '/academy/privacy' => sub {
    my $enabled=foundation_auth_enabled();
    return template 'AcademyPrivacy',{unlocked=>session('academy_unlocked'),
      authenticated=>$enabled ? Academy::ApiRoutes->learner_signed_in(session->id) : 0,
      admin_authenticated=>$enabled ? Academy::ApiRoutes->administrator_authorized(session->id) : 0,
      professor_access=>$enabled ? Academy::ApiRoutes->professor_authorized(session->id) : 0,previous_page=>'/'};
};

post '/api/chess/unlock' => sub {
    content_type 'application/json';
    my $body = request->body // '';
    my $data = length($body) <= 4096 ? eval { JSON::PP::decode_json($body) } : undef;
    my $result = $challenge->verify($data);
    unless ($result->{ok}) {
        status 400;
        return JSON::PP::encode_json({ ok => JSON::PP::false, error => $result->{error} });
    }
    session academy_unlocked => 1;
    return JSON::PP::encode_json({ ok => JSON::PP::true, unlocked => JSON::PP::true });
};

sub first_lesson_page {
    my ($page, $url, $previous) = @_;
    my $assessment_id; my $assessment_classes=[]; my $assessment_default=0; my $study_lesson_id;
    if (foundation_auth_enabled()) {
        my $overview=eval {Academy::ApiRoutes->learner_overview(session->id)};
        if ($overview) {
            my ($first)=grep {$_->{position}==1 && $_->{unlocked} && $_->{student_available}} @{$overview->{data}{lessons}};
            $study_lesson_id=$first->{id} if $first;
            $assessment_id=$first->{id} if $first && $first->{assessment_enabled};
            $assessment_classes=$overview->{data}{classes};
            $assessment_default=$overview->{data}{independent_approved} || @$assessment_classes == 1;
        }
    }
    return template $page, {
        canonical_url => config->{canonical_site_url} . $url,
        previous_page => $previous,
        next_locked => 1,
        authenticated => foundation_auth_enabled(),
        linux_choice => ($page eq 'LinuxChoice' || $page eq 'DebianGuide') ? 1 : 0,
        assessment_id => $assessment_id,
        study_lesson_id => $study_lesson_id,
        assessment_classes => $assessment_classes,
        assessment_default => $assessment_default,
    };
}

sub foundation_auth_enabled {
    return (($ENV{PERLACADEMY_FOUNDATION_MODE} // '') eq '1' && ($ENV{PERLACADEMY_LOCAL_AUTH_MODE} // '') eq '1') ? 1 : 0;
}
sub ceo_preview_authorized {
    return foundation_auth_enabled() && Academy::ApiRoutes->administrator_ceo_authorized(session->id);
}
sub first_lesson_gate {
    return redirect '/' unless session('academy_unlocked');
    if (foundation_auth_enabled()) {
        return redirect '/academy/sign-in' unless Academy::ApiRoutes->learner_signed_in(session->id);
        return redirect '/academy/waiting' unless Academy::ApiRoutes->learner_authorized(session->id);
    }
    return;
}

get '/academy/waiting' => sub {
    return redirect '/' unless session('academy_unlocked');
    return redirect '/academy/sign-in' unless foundation_auth_enabled() && Academy::ApiRoutes->learner_signed_in(session->id);
    return redirect '/Step01' if Academy::ApiRoutes->learner_authorized(session->id);
    return template 'AcademyWaiting',{authenticated=>1,unlocked=>1,
      professor_access=>Academy::ApiRoutes->professor_authorized(session->id),previous_page=>'/'};
};

for my $number (1 .. 9) {
    my $name = sprintf 'Step%02d', $number;
    get "/$name" => sub {
        my %preview=(1=>1,2=>2,3=>3,4=>9,5=>10,6=>6,7=>7,8=>11,9=>8);
        return redirect '/academy/admin/preview/'.$preview{$number} if ceo_preview_authorized();
        return redirect '/' if $number > 1;
        my $denied=first_lesson_gate();return $denied if $denied;
        return first_lesson_page('LinuxChoice', '/Step01', '/');
    };
}

get '/Step01/slackware' => sub {
    return redirect '/academy/admin/preview/1/slackware' if ceo_preview_authorized();
    my $denied=first_lesson_gate();return $denied if $denied;
    return first_lesson_page('SlackwareGuide', '/Step01/slackware', '/Step01');
};

get '/Step01/debian' => sub {
    return redirect '/academy/admin/preview/1/debian' if ceo_preview_authorized();
    my $denied=first_lesson_gate();return $denied if $denied;
    return first_lesson_page('DebianGuide', '/Step01/debian', '/Step01');
};

# Preserve legacy form links without allowing them to bypass lesson locks.
post '/' => sub { redirect(session('academy_unlocked') ? '/Step01' : '/') };
for my $number (2 .. 9) {
    my $name = sprintf 'Step%02d', $number;
    post "/$name" => sub { redirect '/' };
}


get '/login'  => sub { redirect(foundation_auth_enabled() ? '/academy/sign-in' : '/') };
get '/logout' => sub { redirect '/' };

# The incomplete foundation is disabled by default. Explicit activation
# requires a separately configured DBIC session database and session limits.
if (($ENV{PERLACADEMY_FOUNDATION_MODE} // '') eq '1') {
    require Academy::ApiRoutes;
    Academy::ApiRoutes->install_from_config;
    if (($ENV{PERLACADEMY_LOCAL_AUTH_MODE} // '') eq '1') {
        require Academy::AuthRoutes;
        Academy::AuthRoutes->install_from_config;
        require Academy::AdminRoutes;
        Academy::AdminRoutes->install;
        require Academy::ProfessorRoutes;
        Academy::ProfessorRoutes->install;
        if (($ENV{PERLACADEMY_REGISTRATION_MODE} // '') eq '1') {
            require Academy::RegistrationConfig;
            Academy::RegistrationConfig->install_from_config;
        }
        if (($ENV{PERLACADEMY_OIDC_MODE} // '') eq '1') {
            require Academy::OIDCConfig;
            my $prepared=Academy::OIDCConfig->prepare(config,$ENV{PERLACADEMY_OIDC_CLIENT_SECRET});
            require Academy::OIDCRoutes;
            Academy::OIDCRoutes->install(prepared=>$prepared);
        }
    }
}

1;
