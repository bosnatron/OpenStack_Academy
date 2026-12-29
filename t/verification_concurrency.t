use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::Verification;

plan skip_all => 'fork test requires a native fork-capable Perl' if $^O eq 'MSWin32';
my $dir=tempdir(CLEANUP=>1); my $file="$dir/race.sqlite";
Academy::Migrations->apply(database_path=>$file,migration_dir=>'migrations');
sub connection {
    my $db=DBI->connect("dbi:SQLite:dbname=$file",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
    $db->do('PRAGMA foreign_keys=ON'); $db->sqlite_busy_timeout(5000); return $db;
}
my $db=connection();
my $v=Academy::Verification->new(dbh=>$db);
my $pending=$v->register_learner(username=>'race',contact_email=>'race@example.test',expires_at=>time+300);
my $token=$pending->{verification_token};
undef $v; $db->disconnect; undef $db;
pipe(my $read,my $write) or die $!;
my @pids;
for my $n (1..2) {
    my $pid=fork(); die 'fork failed' unless defined $pid;
    if (!$pid) {
        close $write; my $byte; sysread($read,$byte,1)==1 or exit 3;
        my $child=connection(); my $service=Academy::Verification->new(dbh=>$child);
        my $ok=eval {$service->consume_and_set_password(token=>$token,new_password=>'fictional-password');1} ? 1 : 0;
        open my $fh,'>',"$dir/result-$n" or exit 4;print $fh $ok;close $fh;
        $child->disconnect; exit 0;
    }
    push @pids,$pid;
}
close $read;syswrite($write,'xx')==2 or die $!;close $write;
my @exit;
for my $pid (@pids) {waitpid($pid,0);push @exit,$?}
is_deeply(\@exit,[0,0],'both isolated worker processes complete');
my @results;
for my $n (1..2) {open my $fh,'<',"$dir/result-$n" or die $!;push @results,scalar <$fh>;close $fh}
is_deeply([sort @results],[0,1],'one concurrent consumer succeeds and the other is rejected');
$db=connection();
is($db->selectrow_array(q{SELECT COUNT(*) FROM academy_verification_challenges WHERE state='used'}),1,'one matching challenge is recorded used');
is($db->selectrow_array('SELECT identity_verified FROM academy_accounts WHERE id=?',undef,$pending->{account_id}),1,'identity is verified once');
$db->disconnect;
done_testing;
