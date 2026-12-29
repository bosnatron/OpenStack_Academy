package Academy::EmailAddress;
use strict;
use warnings;
use Email::Address::XS ();
use Exporter 'import';
our @EXPORT_OK=qw(valid_email);
sub valid_email {
    my ($value)=@_;
    return 0 unless defined($value) && !ref($value) && length($value)<=254 && $value !~ /[\x00-\x20\x7f]/;
    my @parsed=Email::Address::XS->parse($value);
    return @parsed==1 && defined($parsed[0]->address) && $parsed[0]->address eq $value && $value =~ /\@/ ? 1 : 0;
}
1;
