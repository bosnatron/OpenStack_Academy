#!/usr/bin/env perl
use strict;use warnings;
use Digest::SHA qw(sha256 sha256_hex);
use MIME::Base64 qw(encode_base64);
use feature 'fc';
use Encode qw(encode decode FB_CROAK);
use Unicode::Normalize qw(NFC);
use FindBin;use Fcntl qw(O_WRONLY O_CREAT O_EXCL);

# Offline maintenance tool: provide a reviewed public list and a NEW output
# path. It never reads user credentials and never contacts a remote service.
@ARGV==2 or die "usage: perl tools/build-common-passwords.pl PUBLIC_LIST NEW_OUTPUT\n";
my ($source,$output)=@ARGV;
open my $input,'<:raw',$source or die "cannot read source\n";
my %seen;my $lines=0;my $skipped=0;
while (my $line=<$input>) {
    $line =~ s/\r?\n\z//;
    ++$lines;
    if (!length($line) || $line =~ /[\x00-\x1f\x7f]/ || length($line)>1024) {++$skipped;next}
    my $decoded=decode('UTF-8',$line,FB_CROAK);
    my $normalized=fc(NFC($decoded));
    $seen{substr(sha256(encode('UTF-8',$normalized,FB_CROAK)),0,12)}=1;
}
close $input or die "source read failed\n";
die "empty source\n" unless keys %seen;
my $binary=join('',sort keys %seen);my $count=scalar keys %seen;my $digest=sha256_hex($binary);
open my $template,'<:raw',"$FindBin::Bin/../lib/Academy/CommonPasswords.pm" or die "cannot read template\n";
local $/;my $content=<$template>;close $template;
my ($head)=split /\n__DATA__\n/,$content,2;
die "invalid template\n" unless defined($head) && $head =~ /common-password blocklist unavailable/;
my $changed=($head =~ s/length\(\$binary\)==\d+ && sha256_hex\(\$binary\) eq '[0-9a-f]{64}'/"length(\$binary)==".length($binary)." && sha256_hex(\$binary) eq '$digest'"/e);
die "invalid length template\n" unless $changed==1;
$changed=($head =~ s/scalar\(keys %COMMON\)==\d+/"scalar(keys %COMMON)==$count"/e);
die "invalid count template\n" unless $changed==1;
my $encoded=encode_base64($binary,'');$encoded =~ s/(.{1,76})/$1\n/g;
sysopen my $out,$output,O_WRONLY|O_CREAT|O_EXCL,0600 or die "output already exists or unavailable\n";
binmode $out;print {$out} $head,"\n__DATA__\n",$encoded or die "output failed\n";close $out or die "output failed\n";
print "source_lines=$lines skipped=$skipped unique_fingerprints=$count fingerprint_sha256=$digest\n";
