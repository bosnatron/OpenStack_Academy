use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use Digest::SHA qw(sha256_hex);
use DBI;
use Academy::Migrations;
use Academy::CourseSetup;
use Academy::AchievementCatalog;
my $dir=tempdir(CLEANUP=>1);
sub db {my ($file)=@_;my $h=DBI->connect("dbi:SQLite:dbname=$file",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1,sqlite_allow_multiple_statements=>1});$h->do('PRAGMA foreign_keys=ON');return $h}
sub prior_schema {
 my ($path)=@_;my $h=db($path);$h->do('CREATE TABLE academy_schema_migrations (name TEXT PRIMARY KEY,sha256 TEXT NOT NULL)');
 opendir my $dh,'migrations' or die $!;my @names=sort grep {/\A0(?:0[1-9]|1[0-9]|2[0-6])_.*\.sql\z/} readdir $dh;closedir $dh;
 is(scalar @names,26,'fixture contains the original migrations');
 for my $name (@names) {open my $f,'<:raw',"migrations/$name" or die $!;local $/;my $sql=<$f>;close $f;$h->do($sql);$h->do('INSERT INTO academy_schema_migrations(name,sha256) VALUES(?,?)',undef,$name,sha256_hex($sql))}
 return $h;
}
sub apply_historical_027 {
 my ($h)=@_;my $name='027_competency_bindings.sql';open my $f,'<:raw',"migrations/$name" or die $!;local $/;my $sql=<$f>;close $f;
 $h->do($sql);$h->do('INSERT INTO academy_schema_migrations(name,sha256) VALUES(?,?)',undef,$name,sha256_hex($sql));
}
my $path="$dir/old.sqlite";my $h=prior_schema($path);
$h->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
$h->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'learner','active')});$h->do('INSERT INTO academy_learners(id) VALUES(2)');
for my $i (1..11) {$h->do('INSERT INTO academy_lessons(id,position) VALUES(?,?)',undef,100+$i,$i)}
for my $i (1..10) {$h->do('UPDATE academy_lessons SET next_lesson_id=? WHERE id=?',undef,101+$i,100+$i)}
$h->do('INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(2,108,1)');$h->disconnect;
ok(!eval {Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');1},'pre-binding course is not guessed during upgrade');
$h=db($path);is($h->selectrow_array('SELECT unlocked FROM academy_progress WHERE learner_id=2 AND lesson_id=108'),1,'refused upgrade preserves original progress');
# Reproduce a previously applied historical binding migration in a fictional
# fixture. The current upgrader does not run that inference on old courses.
apply_historical_027($h);$h->disconnect;
is(Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations'),2,'bound existing course applies the reorder and login migrations');
$h=db($path);my $original=$h->selectall_arrayref('SELECT competency_id,lesson_id FROM academy_competency_bindings ORDER BY competency_id',{Slice=>{}});
is(scalar @$original,11,'eleven existing lesson identities are bound');
is($h->selectrow_array(q{SELECT lesson_id FROM academy_competency_bindings WHERE competency_id='perl.first_programs'}),108,'Perl is bound to the original lesson identity');
$h->do('UPDATE academy_lessons SET position=position+100 WHERE position>=3');$h->do('UPDATE academy_lessons SET position=position-99 WHERE position>=103');
$h->do('INSERT INTO academy_lessons(id,position) VALUES(200,3)');
is_deeply($h->selectall_arrayref('SELECT competency_id,lesson_id FROM academy_competency_bindings ORDER BY competency_id',{Slice=>{}}),$original,'inserting a fictional lesson does not change any competency binding');
is($h->selectrow_array('SELECT unlocked FROM academy_progress WHERE learner_id=2 AND lesson_id=108'),1,'existing learner progress is preserved');
$h->disconnect;$h=db($path);is_deeply($h->selectall_arrayref('SELECT competency_id,lesson_id FROM academy_competency_bindings ORDER BY competency_id',{Slice=>{}}),$original,'bindings persist across database restart');$h->disconnect;
my $partial="$dir/partial.sqlite";$h=prior_schema($partial);$h->do('INSERT INTO academy_lessons(id,position) VALUES(77,1)');apply_historical_027($h);$h->disconnect;
ok(!eval {Academy::Migrations->apply(database_path=>$partial,migration_dir=>'migrations');1},'partial unbound course is held for review');$h=db($partial);
is($h->selectrow_array('SELECT COUNT(*) FROM academy_competency_bindings'),0,'partial prior course is left unbound rather than guessed');$h->disconnect;
my $fresh="$dir/fresh.sqlite";Academy::Migrations->apply(database_path=>$fresh,migration_dir=>'migrations');$h=db($fresh);
$h->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1)');$h->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active')});
is(Academy::CourseSetup->new(dbh=>$h)->initialize(administrator_id=>1),11,'normal course initialization succeeds');
is($h->selectrow_array('SELECT COUNT(*) FROM academy_competency_bindings'),11,'new course binds all permanent competency identities');
$h->disconnect;done_testing;
