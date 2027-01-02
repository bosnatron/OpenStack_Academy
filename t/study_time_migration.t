use strict;use warnings;use Test::More;use File::Temp qw(tempdir);use Digest::SHA qw(sha256_hex);use DBI;use Academy::Migrations;
my $dir=tempdir(CLEANUP=>1);my $path="$dir/old.sqlite";
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1,sqlite_allow_multiple_statements=>1});
$db->do('PRAGMA foreign_keys=ON');$db->do('CREATE TABLE academy_schema_migrations (name TEXT PRIMARY KEY,sha256 TEXT NOT NULL)');
opendir my $dh,'migrations' or die $!;my @files=sort grep {/\A0(?:0[1-9]|1[0-9]|2[0-9])_.*\.sql\z/} readdir $dh;closedir $dh;
for my $name (@files) {open my $fh,'<:raw',"migrations/$name" or die $!;local $/;my $sql=<$fh>;close $fh;$db->do($sql);$db->do('INSERT INTO academy_schema_migrations(name,sha256) VALUES(?,?)',undef,$name,sha256_hex($sql))}
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1)');$db->do('INSERT INTO academy_learners(id) VALUES(1)');$db->do('INSERT INTO academy_lessons(id,position) VALUES(1,1)');
my $now=int(time);$db->do('INSERT INTO academy_study_time(learner_id,lesson_id,started_at,accumulated_seconds,running_since) VALUES(1,1,?,?,?)',undef,$now-60,100,$now-60);
$db->disconnect;is(Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations'),1,'existing 29-migration database upgrades once');
$db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
my $row=$db->selectrow_hashref('SELECT started_at,accumulated_seconds,running_since,revision FROM academy_study_time WHERE learner_id=1 AND lesson_id=1');
is($row->{started_at},$now-60,'migration preserves original start');cmp_ok($row->{accumulated_seconds},'>=',160,'migration preserves prior effective elapsed total');ok(!defined($row->{running_since}),'legacy unbounded clock is stopped');is($row->{revision},2,'legacy state revision advances');
$db->disconnect;is(Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations'),0,'automatic-study migration is idempotent');done_testing;
