package Web;
use strict;
use warnings;
use Dancer2;
use JSON::PP ();
use Academy::ChessChallenge;
our $VERSION = '0.2.0';

my $challenge = Academy::ChessChallenge->new(
    catalog_path => path(config->{appdir}, 'public', 'data', 'mate-in-three.json'),
);

get '/' => sub {
    my $unlocked = session('academy_unlocked') ? 1 : 0;
    template 'index', { unlocked => $unlocked,
        canonical_url => config->{canonical_site_url} . '/',
        next_page => $unlocked ? '/Step01' : undef };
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
    return template $page, {
        canonical_url => config->{canonical_site_url} . $url,
        previous_page => $previous,
        next_locked => 1,
        linux_choice => ($page eq 'LinuxChoice' || $page eq 'DebianGuide') ? 1 : 0,
    };
}

for my $number (1 .. 9) {
    my $name = sprintf 'Step%02d', $number;
    get "/$name" => sub {
        return redirect '/' unless session('academy_unlocked');
        return redirect '/' if $number > 1;
        return first_lesson_page('LinuxChoice', '/Step01', '/');
    };
}

get '/Step01/slackware' => sub {
    return redirect '/' unless session('academy_unlocked');
    return first_lesson_page('SlackwareGuide', '/Step01/slackware', '/Step01');
};

get '/Step01/debian' => sub {
    return redirect '/' unless session('academy_unlocked');
    return first_lesson_page('DebianGuide', '/Step01/debian', '/Step01');
};

# Preserve legacy form links without allowing them to bypass lesson locks.
post '/' => sub { redirect(session('academy_unlocked') ? '/Step01' : '/') };
for my $number (2 .. 9) {
    my $name = sprintf 'Step%02d', $number;
    post "/$name" => sub { redirect '/' };
}


get '/login'  => sub { redirect '/' };
get '/logout' => sub { redirect '/' };

1;
