use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::Verification;
plan skip_all => 'fork test requires a native fork-capable Perl' if $^O eq 'MSWin32';
my $dir=tempdir(CLEANUP=>1);my $file="$dir/race.sqlite";
Academy::Migrations->apply(database_path=>$file,migration_dir=>'migrations');
sub connection {
    my $db=DBI->connect("dbi:SQLite:dbname=$file",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
    $db->do('PRAGMA foreign_keys=ON');$db->sqlite_busy_timeout(5000);return $db;
}
pipe(my $read,my $write) or die $!;
my @pids;
for my $n (1..2) {
    my $pid=fork();die 'fork failed' unless defined $pid;
    if (!$pid) {
        close $write;my $byte;sysread($read,$byte,1)==1 or exit 3;
        my $db=connection();my $v=Academy::Verification->new(dbh=>$db);
        my $result=eval {$v->register_or_reissue(username=>'race',contact_email=>'race@example.test',expires_at=>time+300)};
        open my $fh,'>',"$dir/result-$n" or exit 4;print $fh ($result ? $result->{account_id} : 'error');close $fh;
        $db->disconnect;exit 0;
    }
    push @pids,$pid;
}
close $read;syswrite($write,'xx')==2 or die $!;close $write;
my @exit;for my $pid (@pids) {waitpid($pid,0);push @exit,$?}
is_deeply(\@exit,[0,0],'both isolated registration workers complete');
my @results;for my $n (1..2) {open my $fh,'<',"$dir/result-$n" or die $!;push @results,scalar <$fh>;close $fh}
ok($results[0] =~ /\A[1-9][0-9]*\z/ && $results[0] eq $results[1],'concurrent retries return the same pending account');
my $db=connection();
is($db->selectrow_array('SELECT COUNT(*) FROM academy_local_identities'),1,'only one identity exists');
is($db->selectrow_array(q{SELECT COUNT(*) FROM academy_verification_challenges WHERE state='open'}),1,'only one verification challenge remains open');
is($db->selectrow_array(q{SELECT COUNT(*) FROM academy_verification_challenges WHERE state='revoked'}),1,'the earlier challenge is revoked');
$db->disconnect;
done_testing;
