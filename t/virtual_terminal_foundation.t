use strict;
use warnings;
use utf8;
use Test::More;
use Academy::VirtualTerminal;
my $res=Academy::VirtualTerminal->run(input=>'whoami',language=>'en');
is_deeply($res,{simulated=>1,accepted=>1,output=>'terra'},'known input returns only fixture output');
is(Academy::VirtualTerminal->run(input=>'pwd',language=>'bs')->{output},'/home/terra','practice path is fixed');
for my $unsafe ('whoami; echo dangerous', '$(whoami)', '../x', "whoami\nwhoami", 'cat /etc/passwd') {
    my $r=Academy::VirtualTerminal->run(input=>$unsafe,language=>'en');
    ok(!$r->{accepted} && $r->{simulated}, 'unlisted input is inert');
}
my $ok=eval { Academy::VirtualTerminal->run(input=>'x',language=>'xx'); 1 };
ok(!$ok,'unsupported language rejected');
$ok=eval { Academy::VirtualTerminal->run(input=>'x' x 257); 1 };
ok(!$ok,'oversized input rejected');
done_testing;
