use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use POSIX ();
use Academy::CommonPasswords;
use Academy::Password qw(validate_new_password);

plan skip_all=>'requires fork' if $^O eq 'MSWin32';
my $dir=tempdir(CLEANUP=>1);
my $valid='Fictional amber tide sequence marker 7314';
my $blocked=join('',('password') x 2);

sub run_workers {
    my ($label,$count)=@_;
    pipe(my $start_read,my $start_write) or die 'fixture pipe unavailable';
    my @workers;
    for (1..$count) {
        my $pid=fork();die 'fixture fork unavailable' unless defined $pid;
        if (!$pid) {
            close $start_write;
            my $signal='';sysread($start_read,$signal,1)==1 or POSIX::_exit(2);
            chdir $dir or POSIX::_exit(3);
            local $/;
            my $ok=eval {
                validate_new_password($valid);
                die 'common password was not rejected' unless Academy::CommonPasswords->is_common($blocked);
                die 'case variant was not rejected' unless Academy::CommonPasswords->is_common(uc($blocked));
                1;
            };
            POSIX::_exit($ok ? 0 : 4);
        }
        push @workers,$pid;
    }
    close $start_read;
    syswrite($start_write,'x' x $count)==$count or die 'fixture barrier unavailable';
    close $start_write;
    for my $pid (@workers) {waitpid($pid,0);is($?,0,"$label worker loaded, accepted a valid value and rejected common values")}
}

run_workers('cold concurrent',6);
ok(validate_new_password($valid),'parent can load after cold children have finished');
run_workers('parent preloaded',3);
done_testing;
