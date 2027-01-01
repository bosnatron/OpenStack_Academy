#!/bin/sh
set -eu
: "${ACADEMY_HOME:?set a new fixture directory under /workspace}"
: "${ACADEMY_REPO:?set the candidate checkout}"
: "${PERL5LIB:?set the test dependency library}"
case "$ACADEMY_HOME" in /workspace/*) ;; *) echo 'fixture must be under /workspace' >&2; exit 1;; esac
mkdir -p "$ACADEMY_HOME"
export ACADEMY_HOME ACADEMY_REPO ACADEMY_DB="$ACADEMY_HOME/academy.sqlite" ACADEMY_BROWSER_PORT="${ACADEMY_BROWSER_PORT:-15470}"
cd "$ACADEMY_REPO"
perl -Ilib t/fixtures/curriculum_revision_seed.pl
perl t/fixtures/curriculum_revision_config.pl
export DANCER_CONFDIR="$ACADEMY_HOME" PERLACADEMY_FOUNDATION_MODE=1 PERLACADEMY_LOCAL_AUTH_MODE=1 PERLACADEMY_CSRF_SECURE=0
export PERLACADEMY_CSRF_SECRET="$(openssl rand -hex 32)" PERLACADEMY_RATE_SECRET="$(openssl rand -hex 32)"
exec /workspace/work/perl-academy-deps/bin/plackup --host 127.0.0.1 --port "$ACADEMY_BROWSER_PORT" bin/app.psgi
