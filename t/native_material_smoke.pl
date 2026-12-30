use strict;
use warnings;
use DBI ();
use DBD::SQLite ();

die "This check is for native macOS only.\n" unless $^O eq 'darwin';
die "Expected Perl 5.34.1.\n" unless $^V eq v5.34.1;
die "Expected DBI 1.643.\n" unless $DBI::VERSION eq '1.643';
die "Expected DBD::SQLite 1.64.\n" unless $DBD::SQLite::VERSION eq '1.64';

print "Native baseline: Perl $^V, DBI $DBI::VERSION, DBD::SQLite $DBD::SQLite::VERSION\n";
print "DBI path: $INC{'DBI.pm'}\nSQLite driver path: $INC{'DBD/SQLite.pm'}\n";
print "Running isolated application startup and file-backed material readback tests.\n";
my $status=system {$^X} $^X,'-Ilib','-MTest::Harness','-e',
    'runtests(qw(t/auth_web_foundation.t t/material_corruption_boundary.t t/material_corruption_paging.t t/material_blob_boundary.t t/material_utf16_publication.t t/material_write_integrity.t))';
die "Unable to run isolated test harness.\n" if $status == -1;
die "Native startup and readback test failed.\n" if $status != 0;
print "Native startup and material readback passed.\n";
