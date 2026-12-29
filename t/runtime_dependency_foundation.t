use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use File::Path qw(make_path);
use File::Copy qw(copy);
use Cwd qw(getcwd);
use JSON::PP ();
use version ();

# Run MakeMaker in an isolated directory: inspect the distribution metadata,
# not just the text of the source file. No network or installation is used.
my $root=getcwd();my $tmp=tempdir(CLEANUP=>1);make_path("$tmp/lib");
copy('Makefile.PL',"$tmp/Makefile.PL") or die $!;
copy('lib/Web.pm',"$tmp/lib/Web.pm") or die $!;
chdir($tmp) or die $!;
my $rc=system($^X,'Makefile.PL');
chdir($root) or die $!;
is($rc,0,'MakeMaker creates metadata in the disposable directory');
open my $fh,'<',"$tmp/MYMETA.json" or die $!;local $/;my $meta=JSON::PP::decode_json(<$fh>);close $fh;
my $runtime=$meta->{prereqs}{runtime}{requires};
for my $entry (['Crypt::JWT','0.039'],['Mojolicious','9.57']) {
    my ($module,$minimum)=@$entry;
    ok(defined($runtime->{$module}) && version->parse($runtime->{$module}) >= version->parse($minimum),"MakeMaker requires $module $minimum at runtime");
}

# Evaluate the project's declarative cpanfile with a restricted recording DSL.
{
    package AcademyCpanfileCheck;
    our %requires;
    our $phase='runtime';
    sub requires { my ($name,$version)=@_;$requires{$phase}{$name}=$version }
    sub recommends { }
    sub on { my ($new,$body)=@_;local $phase=$new;$body->() }
}
open my $cf,'<','cpanfile' or die $!;my $cpan=<$cf>;close $cf;
my $ok=eval "package AcademyCpanfileCheck; $cpan\n1;";
ok($ok,'cpanfile requirements can be evaluated') or diag($@);
for my $entry (['Crypt::JWT','0.039'],['Mojolicious','9.57']) {
    my ($module,$minimum)=@$entry;my $found=$AcademyCpanfileCheck::requires{runtime}{$module};
    ok(defined($found) && version->parse($found) >= version->parse($minimum),"cpanfile requires $module $minimum at runtime");
}
done_testing;
