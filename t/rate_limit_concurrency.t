use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::RateLimit;
plan skip_all=>'fork test requires a native fork-capable Perl' if $^O eq 'MSWin32';
my $dir=tempdir(CLEANUP=>1);my $path="$dir/rate.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
pipe(my $read,my $write) or die $!;my @pids;
for my $n (1..5) {
    my $pid=fork();die 'fork failed' unless defined $pid;
    if (!$pid) {
        close $write;my $byte;sysread($read,$byte,1)==1 or exit 3;
        my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');$db->sqlite_busy_timeout(5000);
        my $rate=Academy::RateLimit->new(dbh=>$db,secret=>'fictional-rate-limit-secret-0123456789',clock=>sub{1000});
        my $ok=eval {$rate->consume(buckets=>[{namespace=>'login_source',value=>'192.0.2.1',maximum=>2,window=>60}])};
        exit 4 if $@;
        open my $fh,'>',"$dir/result-$n" or exit 5;print $fh $ok;close $fh;$db->disconnect;exit 0;
    }
    push @pids,$pid;
}
close $read;syswrite($write,'xxxxx')==5 or die $!;close $write;
my @exits;for my $pid (@pids) {waitpid($pid,0);push @exits,$?}
is_deeply(\@exits,[0,0,0,0,0],'all five workers completed');
my @values;for my $n (1..5) {open my $fh,'<',"$dir/result-$n" or die $!;push @values,scalar <$fh>;close $fh}
is(scalar(grep {$_ eq '1'} @values),2,'only configured number of concurrent requests pass');
is(scalar(grep {$_ eq '0'} @values),3,'remaining concurrent requests are blocked');
done_testing;
