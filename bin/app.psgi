#!/usr/bin/env perl

use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";

use Web;
my $app = Web->to_app;

# Opt in by configuring a private local SQLite file. Without it, preserve
# Academy's existing behavior (including Dancer2 session cookies).
if (defined($ENV{ACADEMY_VISITOR_DB}) && length($ENV{ACADEMY_VISITOR_DB})) {
    require Academy::VisitorMiddleware;
    $app = Academy::VisitorMiddleware->wrap(
        $app, db_path => $ENV{ACADEMY_VISITOR_DB}
    );
}

# Foundation mode requires explicit CSRF configuration. Insecure-cookie mode
# is restricted to direct loopback requests for local development only.
if (($ENV{PERLACADEMY_FOUNDATION_MODE} // '') eq '1') {
    require Academy::CSRF;
    my $secure=$ENV{PERLACADEMY_CSRF_SECURE};
    $app=Academy::CSRF->wrap($app,secret=>$ENV{PERLACADEMY_CSRF_SECRET},secure=>$secure);
    if ($secure eq '0') {
        require Academy::LoopbackGate;
        $app=Academy::LoopbackGate->wrap($app);
    }
}
$app;
