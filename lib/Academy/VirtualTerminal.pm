package Academy::VirtualTerminal;
use strict;
use warnings;
use Carp qw(croak);

# Inert practice only. No command is passed to a shell or the operating system.
my %OUTPUT = (
    'whoami' => 'terra',
    'pwd' => '/home/terra',
    'cat /etc/debian_version' => '13 (example)',
);
sub run {
    my ($class, %args) = @_;
    my $language = $args{language} // 'bs';
    croak 'unsupported language' unless $language eq 'bs' || $language eq 'en';
    my $input = $args{input};
    croak 'invalid input' if !defined($input) || ref($input) || length($input) > 256;
    return { simulated => 1, accepted => 1, output => $OUTPUT{$input} } if exists $OUTPUT{$input};
    return { simulated => 1, accepted => 0, output => $language eq 'bs' ? 'Nepoznata naredba za vježbu.' : 'Unknown practice command.' };
}
1;
