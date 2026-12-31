use strict;
use warnings;
use Test::More;
use Academy::AchievementCatalog;
my $items=Academy::AchievementCatalog->competencies;
is(scalar(@$items),11,'catalog defines eleven competencies');
my %ids;
for my $item (@$items) {
    like($item->{id},qr/\A[a-z][a-z0-9]*\.[a-z_]+\z/,'competency ID is permanent and semantic');
    ok(!$ids{$item->{id}}++,'competency ID is unique');
    ok(length($item->{name_bs}) && length($item->{name_en}),'both display languages are present');
}
my $medals=Academy::AchievementCatalog->medals;
is(scalar(@$medals),4,'catalog defines four medals');
my %medal_ids;
for my $medal (@$medals) {
    ok(!$medal_ids{$medal->{id}}++,'medal ID is unique');
    my %required;
    ok(@{$medal->{prerequisites}}>0 && !grep(!$ids{$_} || $required{$_}++,@{$medal->{prerequisites}}),'explicit prerequisites are known and unique');
}
for my $i (1..$#$medals) {
    my %later=map {$_=>1} @{$medals->[$i]{prerequisites}};
    ok(!grep(!$later{$_},@{$medals->[$i-1]{prerequisites}}),'each progression medal includes all earlier prerequisites');
    ok(@{$medals->[$i]{prerequisites}}>@{$medals->[$i-1]{prerequisites}},'each progression medal requires an additional achievement');
}
my ($graduate)=grep {$_->{id} eq 'medal.perlacademy_graduate'} @$medals;
is_deeply([sort @{$graduate->{prerequisites}}],[sort keys %ids],'graduate medal explicitly requires all eleven competencies');
$items->[0]{name_en}='modified';$medals->[0]{prerequisites}[0]='modified';
is(Academy::AchievementCatalog->competencies->[0]{name_en},'Safe Start','callers cannot mutate catalog entries');
is(Academy::AchievementCatalog->medals->[0]{prerequisites}[0],'linux.safe_start','callers cannot mutate prerequisite lists');
ok(!eval {Academy::AchievementCatalog->competency('lesson.1');1},'lesson number cannot impersonate a competency');
done_testing;
