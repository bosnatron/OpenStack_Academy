use strict;
use warnings;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::SQLiteCompat;

my $dir = tempdir(CLEANUP => 1);
my $file = "$dir/compat.sqlite";
my $db = DBI->connect("dbi:SQLite:dbname=$file", '', '', { RaiseError => 1, PrintError => 0, AutoCommit => 1 });
$db->do('CREATE TABLE academy_accounts (id INTEGER PRIMARY KEY)');
$db->do('CREATE TABLE sample (id INTEGER PRIMARY KEY, value TEXT)');
Academy::SQLiteCompat::configure($db);
$db->do('INSERT INTO sample VALUES (1, ?)', undef, 'Čas i rješenje');
is($db->selectrow_array('SELECT value FROM sample WHERE id=1'), 'Čas i rješenje', 'valid Bosnian text round trips');
my ($one,$two) = $db->selectrow_array('SELECT 1, 2');
is_deeply([$one,$two], [1,2], 'list context is preserved');
is(scalar($db->selectrow_array('SELECT 1, 2')), 1, 'scalar context is preserved');
my $scalar_sth = $db->prepare('SELECT 1,2');
$scalar_sth->execute;
is(scalar($scalar_sth->fetchrow_array), 2, 'scalar fetch preserves the last-column result');
$scalar_sth->finish;
ok(!eval { my $value = scalar $db->selectrow_array(q{SELECT 1,CAST(X'FF' AS TEXT)}); 1 }, 'scalar select rejects invalid text in an unreturned column');
ok(!eval { my $s = $db->prepare(q{SELECT CAST(X'FF' AS TEXT),1}); $s->execute; my $value = scalar $s->fetchrow_array; 1 }, 'scalar fetch rejects invalid text in an unreturned column');
ok(!eval { $db->selectcol_arrayref(q{SELECT 1,CAST(X'FF' AS TEXT)}); 1 }, 'column selection rejects invalid text in an unreturned column');
$db->do(q{INSERT INTO sample VALUES (2, CAST(X'FF' AS TEXT))});
SKIP: {
    skip 'old driver compatibility path only', 2 if DBD::SQLite::Constants->can('DBD_SQLITE_STRING_MODE_UNICODE_STRICT');
    $db->{sqlite_unicode} = 0;
    Academy::SQLiteCompat::configure($db);
    ok($db->{sqlite_unicode}, 'reconfiguration restores Unicode decoding on a legacy handle');
    ok(!eval { $db->selectrow_array('SELECT value FROM sample WHERE id=2'); 1 }, 'reconfiguration still rejects invalid text');
    $db->{sqlite_unicode} = 1;
}
for my $case (
    ['selectrow_array', sub { $db->selectrow_array('SELECT value FROM sample WHERE id=2') }],
    ['selectrow_arrayref', sub { $db->selectrow_arrayref('SELECT value FROM sample WHERE id=2') }],
    ['selectrow_hashref', sub { $db->selectrow_hashref('SELECT value FROM sample WHERE id=2') }],
    ['selectall_arrayref', sub { $db->selectall_arrayref('SELECT value FROM sample WHERE id=2') }],
    ['selectall_hashref', sub { $db->selectall_hashref('SELECT id,value FROM sample WHERE id=2', 'id') }],
    ['selectcol_arrayref', sub { $db->selectcol_arrayref('SELECT value FROM sample WHERE id=2') }],
    map { my $method=$_; [$method, sub { my $s=$db->prepare('SELECT value FROM sample WHERE id=2'); $s->execute; $s->$method() }] }
       qw(fetch fetchrow_arrayref fetchrow_array fetchrow_hashref fetchall_arrayref),
) {
    ok(!eval { $case->[1]->(); 1 }, "$case->[0] rejects invalid UTF-8");
}
my $blob = $db->selectrow_array(q{SELECT CAST(X'FF' AS BLOB)});
is(unpack('H*',$blob), 'ff', 'binary values remain binary');
ok(!eval { $db->selectall_hashref('SELECT value,id FROM sample WHERE id=2', 'value'); 1 }, 'selectall_hashref rejects invalid text used as a key');
ok(!eval { my $s=$db->prepare('SELECT value,id FROM sample WHERE id=2'); $s->execute; $s->fetchall_hashref('value'); 1 }, 'fetchall_hashref rejects invalid text used as a key');

my $other = DBI->connect("dbi:SQLite:dbname=$file", '', '', {RaiseError=>1,PrintError=>0,AutoCommit=>1});
$other->do('PRAGMA busy_timeout=0');
$db->do('BEGIN');
ok(!eval { Academy::SQLiteCompat::require_write_transaction($db); 1 }, 'untrusted deferred transaction is rejected');
$db->do('ROLLBACK');
$db->do('BEGIN IMMEDIATE');
Academy::SQLiteCompat::require_write_transaction($db, 1);
ok(!eval { $other->do('BEGIN IMMEDIATE'); 1 }, 'nested operation holds the SQLite writer lock');
$db->do('ROLLBACK');
ok(eval { $other->do('BEGIN IMMEDIATE'); $other->do('ROLLBACK'); 1 }, 'writer lock is released after rollback');
$other->disconnect;
$db->disconnect;

my $wal = DBI->connect("dbi:SQLite:dbname=$file", '', '', {RaiseError=>1,PrintError=>0,AutoCommit=>1});
my $writer = DBI->connect("dbi:SQLite:dbname=$file", '', '', {RaiseError=>1,PrintError=>0,AutoCommit=>1});
$wal->do('PRAGMA journal_mode=WAL');
$wal->do('PRAGMA busy_timeout=0');
$wal->do('BEGIN');
$wal->selectrow_array('SELECT count(*) FROM academy_accounts');
$writer->do('BEGIN IMMEDIATE');
$writer->do('INSERT INTO academy_accounts VALUES (9)');
$writer->do('COMMIT');
ok(!eval { Academy::SQLiteCompat::require_write_transaction($wal, 1); 1 }, 'a stale WAL snapshot cannot be promoted after a competing commit');
$wal->do('ROLLBACK');
is($writer->selectrow_array('SELECT count(*) FROM academy_accounts WHERE id=9'), 1, 'competing committed write is preserved');
$writer->disconnect;
$wal->disconnect;
done_testing;
