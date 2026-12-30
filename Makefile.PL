use strict;
use warnings;
use ExtUtils::MakeMaker;

# Normalize version strings like 6.30_02 to 6.3002,
# so that we can do numerical comparisons on it.
my $eumm_version = $ExtUtils::MakeMaker::VERSION;
$eumm_version =~ s/_//;

WriteMakefile(
    NAME                => 'Web',
    AUTHOR              => q{YOUR NAME <youremail@example.com>},
    VERSION_FROM        => 'lib/Web.pm',
    ABSTRACT            => 'Perl Academy learning website and visitor collection',
    ($eumm_version >= 6.3001
      ? ('LICENSE'=> 'perl')
      : ()),
    PL_FILES            => {},
    PREREQ_PM => {
        'Test::More' => 0,
        'YAML'       => 0,
        'Dancer2'     => '2.3.1',
        'DBI'        => '1.643',
        'DBD::SQLite' => '1.64',
        'Chess::Rep'  => 0.8,
        'DBIx::Class' => '0.082844',
        'Dancer2::Plugin::DBIC' => '0.0100',
        'Dancer2::Plugin::Auth::Extensible' => '0.714',
        'Dancer2::Plugin::Auth::Extensible::Provider::DBIC' => '0.624',
        'Dancer2::Session::DBIC' => '0.120',
        'Dancer2::Plugin::OIDC' => '1.03',
        'OIDC::Client' => '1.08',
        'Crypt::JWT' => '0.039',
        'Mojolicious' => '9.57',
        'Crypt::Argon2' => '0.033',
        'Crypt::URandom' => '0.55',
        'Email::Address::XS' => '1.06',
        'Email::MIME' => '1.956',
        'Email::Sender::Simple' => '2.604',
        'Email::Sender::Transport::SMTP' => '2.604',
        'Authen::SASL' => '2.2100',
        'IO::Socket::SSL' => '2.100',
        'Net::SSLeay' => '2.00',
        'Plack::Middleware::XSRFBlock' => '0.000020',
        'Plack' => '1.0057',
        'PDF::API2' => '2.049',
        'Text::CSV_XS' => '1.65',
        'URI' => '5.40',
    },
    ($eumm_version >= 6.64 ? (TEST_REQUIRES => {
        'HTTP::Request::Common' => 0,
        'HTTP::Cookies' => 0,
        'Test::MockModule' => '0.185.3',
    }) : ()),
    dist                => { COMPRESS => 'gzip -9f', SUFFIX => 'gz', },
);
