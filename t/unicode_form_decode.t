use strict;
use warnings;
use utf8;
use Test::More;
use Encode ();
use Academy::SQLiteCompat ();

my @scalars = (0x010C,0x00E9,0x1F34E,0xFDD0..0xFDEF,map {($_*0x10000+0xFFFE,$_ * 0x10000+0xFFFF)} 0..16);
for my $point (@scalars) {
    my $text=chr($point);
    my $bytes=Encode::encode('utf8',$text,Encode::FB_CROAK() | Encode::LEAVE_SRC());
    my $original=$bytes;
    my $result=eval {Academy::SQLiteCompat::decode_form_value($bytes)};
    ok(defined($result) && $result eq $text,sprintf('U+%04X form bytes decode exactly',$point));
    is($bytes,$original,sprintf('U+%04X input bytes are unchanged',$point));
}
is(Academy::SQLiteCompat::decode_form_value('plain text'),'plain text','ASCII remains unchanged');
ok(!defined(Academy::SQLiteCompat::decode_form_value(undef)),'missing optional field remains undef');
for my $hex (qw(FF 80 C0AF F09F EDA080 F4908080)) {
    my $value=pack('H*',$hex);
    ok(!eval {Academy::SQLiteCompat::decode_form_value($value);1},"invalid form bytes $hex are rejected");
}
for my $point (0xD800,0xDFFF,0x110000) {
    ok(!eval {Academy::SQLiteCompat::decode_form_value(chr($point));1},sprintf('invalid form scalar U+%X is rejected',$point));
}
ok(!eval {Academy::SQLiteCompat::decode_form_value([]);1},'reference input is rejected');
done_testing;
