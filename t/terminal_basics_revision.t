use strict;
use warnings;
use utf8;
use Test::More;

sub read_text {
    my ($path) = @_;
    open my $fh, '<:encoding(UTF-8)', $path or die "$path: $!";
    local $/;
    return <$fh>;
}

my $lesson = read_text('views/Step02.tt');
my %sections;
while ($lesson =~ m{<div lang="(bs|en)" data-lesson-language="\1"[^>]*>(.*?)</div>}sg) {
    $sections{$1} = $2;
}
is_deeply([sort keys %sections], [qw(bs en)], 'both language sections exist');
for my $language (qw(bs en)) {
    my $section = $sections{$language} // '';
    my @blocks = $section =~ m{<pre><code>(.*?)</code></pre>}sg;
    is_deeply([@blocks[0..2]], [
        'setterm --foreground green', 'setterm --foreground red', 'setterm --foreground default',
    ], "$language: the colour exercise is first and in order");
    is_deeply([@blocks[3..7]], ['cd /', 'pwd', 'ls', 'cd ~', 'pwd'],
        "$language: root and home exercise uses the requested order");
    my $early = join '', (split /<h2>/, $section, 4)[0..2];
    like($early, qr/<kbd>Enter<\/kbd>/, "$language: the exercise explains Enter");
    like($section, qr{<strong>root</strong>.*?(?:administratorskog|administrator account)}s,
        "$language: root account is distinguished");
    like($section, qr{<code>~</code>}, "$language: home shorthand is explained");
    like($section, $language eq 'bs' ? qr/emulator.*?(?:drugačije|zanemariti)/s : qr/emulator.*?(?:differently|ignore)/s,
        "$language: graphical terminal differences are disclosed");
}
for my $language (qw(bs en)) {
    my $debian = read_text("views/DebianGuide_${language}.tt");
    for my $colour (qw(green red default)) {
        like($debian, qr/setterm --foreground \Q$colour\E/, "Debian $language retains $colour");
    }
}
done_testing;
