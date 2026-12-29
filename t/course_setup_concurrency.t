use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::CourseSetup;
plan skip_all => 'fork test requires a native fork-capable Perl' if $^O eq 'MSWin32';
my $dir=tempdir(CLEANUP=>1);my $path="$dir/course-race.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
sub connect_db {
    my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
    $db->do('PRAGMA foreign_keys=ON');$db->sqlite_busy_timeout(5000);return $db;
}
my $db=connect_db();$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active')});$db->disconnect;undef $db;
pipe(my $read,my $write) or die $!;my @pids;
for my $n (1..2) {
    my $pid=fork();die 'fork failed' unless defined $pid;
    if (!$pid) {
        close $write;my $byte;sysread($read,$byte,1)==1 or exit 3;
        my $child=connect_db();my $setup=Academy::CourseSetup->new(dbh=>$child);
        my $result=eval {$setup->initialize(administrator_id=>1)};
        open my $fh,'>',"$dir/result-$n" or exit 4;print $fh defined($result) ? $result : 'error';close $fh;
        $child->disconnect;exit 0;
    }
    push @pids,$pid;
}
close $read;syswrite($write,'xx')==2 or die $!;close $write;
my @exit;for my $pid (@pids) {waitpid($pid,0);push @exit,$?}
is_deeply(\@exit,[0,0],'both course setup workers complete');
my @results;for my $n (1..2) {open my $fh,'<',"$dir/result-$n" or die $!;push @results,scalar <$fh>;close $fh}
is_deeply([sort {$a<=>$b} @results],[0,11],'only one worker initializes the course');
$db=connect_db();
is($db->selectrow_array('SELECT COUNT(*) FROM academy_lessons'),11,'concurrent setup creates one course');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_course_audit'),1,'only the actual initialization is audited');
$db->disconnect;
done_testing;
