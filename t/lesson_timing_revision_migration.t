use strict;use warnings;use Test::More;use File::Temp qw(tempdir);use Digest::SHA qw(sha256_hex);use DBI;use Academy::Migrations;
use lib 't/lib'; use BoundCourseFixture;
my $dir=tempdir(CLEANUP=>1);my $path="$dir/old.sqlite";
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1,sqlite_allow_multiple_statements=>1});
$db->do('PRAGMA foreign_keys=ON');$db->do('CREATE TABLE academy_schema_migrations (name TEXT PRIMARY KEY,sha256 TEXT NOT NULL)');
opendir my $d,'migrations' or die $!;my @old=sort grep {/\A0(?:0[1-9]|1[0-9]|2[0-3])_.*\.sql\z/} readdir $d;closedir $d;
is(scalar(@old),23,'fixture constructs the existing twenty-three-migration schema');
for my $name (@old) {open my $fh,'<:raw',"migrations/$name" or die $!;local $/;my $sql=<$fh>;close $fh;$db->do($sql);$db->do('INSERT INTO academy_schema_migrations(name,sha256) VALUES(?,?)',undef,$name,sha256_hex($sql))}
$db->do('INSERT INTO academy_lessons(id,position,study_wait_seconds,answer_wait_seconds) VALUES(1,1,12,3)');$db->disconnect;
ok(!eval {Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');1},'pre-binding course upgrade is held instead of guessing lesson identities');
BoundCourseFixture->prepare($path);
is(Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations'),2,'verified bound course applies reorder and login migrations');
$db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
is_deeply($db->selectrow_arrayref('SELECT study_wait_seconds,answer_wait_seconds,timing_revision FROM academy_lessons WHERE id=1'),[12,3,1],'existing timing is preserved with an initial revision');
$db->do('UPDATE academy_lessons SET study_wait_seconds=0 WHERE id=1');$db->do('UPDATE academy_lessons SET study_wait_seconds=12 WHERE id=1');
is($db->selectrow_array('SELECT timing_revision FROM academy_lessons WHERE id=1'),3,'change and reversion each advance the revision');
$db->do('UPDATE academy_lessons SET study_wait_seconds=12 WHERE id=1');
is($db->selectrow_array('SELECT timing_revision FROM academy_lessons WHERE id=1'),3,'no-op does not advance the revision');
$db->disconnect;done_testing;
