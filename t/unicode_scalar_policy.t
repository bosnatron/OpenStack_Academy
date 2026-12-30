use strict;
use warnings;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use JSON::PP ();
use Academy::Migrations;
use Academy::TeachingMaterials;

my $dir = tempdir(CLEANUP => 1);
my $file = "$dir/scalars.sqlite";
Academy::Migrations->apply(database_path => $file, migration_dir => 'migrations');
my $db = DBI->connect("dbi:SQLite:dbname=$file", '', '', {RaiseError=>1,PrintError=>0,AutoCommit=>1});
$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'professor','active')});
$db->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(2,'verified',1,1)});
$db->do('INSERT INTO academy_lessons(id,position) VALUES(1,1)');
# A previously accepted noncharacter must remain readable after the change.
$db->do(q{INSERT INTO academy_teaching_materials(id,lesson_id,kind,title_bs,title_en,body_bs,body_en,status) VALUES(100,1,'teaching','Staro','Existing',CAST(X'EFB790' AS TEXT),CAST(X'EFB790' AS TEXT),'published')});
my $materials = Academy::TeachingMaterials->new(dbh=>$db);
my $existing = eval { $materials->detail(administrator_id=>1,material_id=>100) };
ok($existing && $existing->{body_bs} eq chr(0xFDD0) && $existing->{body_en} eq chr(0xFDD0), 'previously stored noncharacter remains readable in both languages');

my @points = (0x010C,0x1F34E,0xFDD0,0xFFFE,0xFFFF,0x1FFFE,0x10FFFF);
my @ids;
for my $point (@points) {
    my $label=sprintf('U+%04X',$point); my $text='Rješenje '.chr($point);
    my $id=eval {$materials->create(administrator_id=>1,lesson_id=>1,kind=>'solution',title_bs=>'Čas',title_en=>'Lesson',body_bs=>$text,body_en=>$text)};
    ok(defined $id,"$label create succeeds"); next unless defined $id;
    push @ids,$id;
    my $detail=eval {$materials->detail(administrator_id=>1,material_id=>$id)};
    ok($detail && $detail->{body_bs} eq $text && $detail->{body_en} eq $text,"$label detail round-trips");
    my $updated=eval {$materials->update(administrator_id=>1,material_id=>$id,expected_revision=>1,title_bs=>'Čas',title_en=>'Lesson',body_bs=>$text.' BS',body_en=>$text.' EN');1};
    ok($updated,"$label update succeeds");
    my $published=eval {$materials->set_status(administrator_id=>1,material_id=>$id,expected_revision=>2,status=>'published');1};
    ok($published,"$label publish succeeds");
    for my $lang (qw(bs en)) {
        my $rows=eval {$materials->for_professor(professor_id=>2,lesson_id=>1,language=>$lang)};
        my ($row)=grep {$_->{id} == $id} @{$rows || []};
        ok($row && $row->{body} eq $text.' '.uc($lang),"$label appears intact in $lang professor list");
    }
}
my $unaffected=eval {$materials->detail(administrator_id=>1,material_id=>100)};
ok($unaffected && $unaffected->{body_bs} eq chr(0xFDD0), 'existing content survives unrelated operations');
my $json=eval {JSON::PP::decode_json(JSON::PP::encode_json({v=>chr(0x10FFFF)}))};
ok($json && $json->{v} eq chr(0x10FFFF),'supplementary noncharacter survives JSON');

$db->do('CREATE TABLE scalar_bind_probe (value TEXT)');
my $bad_scalar=chr(0xD800);
for my $case (
    ['do',sub {$db->do('INSERT INTO scalar_bind_probe VALUES (?)',undef,$bad_scalar)}],
    ['execute',sub {my $s=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');$s->execute($bad_scalar)}],
    ['bind_param',sub {my $s=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');$s->bind_param(1,$bad_scalar);$s->execute}],
    ['execute_array',sub {my $s=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');$s->execute_array({},[$bad_scalar])}],
    ['execute_for_fetch',sub {my $s=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');my $done=0;$s->execute_for_fetch(sub {return if $done++;return [$bad_scalar]})}],
) {
    ok(!eval {$case->[1]->();1}, "$case->[0] rejects invalid bound Unicode");
    is($db->selectrow_array('SELECT count(*) FROM scalar_bind_probe'),0,"$case->[0] stores no invalid value");
    $db->do('DELETE FROM scalar_bind_probe');
}
$db->do('INSERT INTO scalar_bind_probe VALUES (?)',undef,chr(0xFDD0));
my $bound_noncharacter=eval {$db->selectrow_array('SELECT value FROM scalar_bind_probe')};
is($bound_noncharacter,chr(0xFDD0),'valid noncharacter works through direct binds');
$db->do('DELETE FROM scalar_bind_probe');
my @noncharacters = (0xFDD0..0xFDEF, map {($_*0x10000+0xFFFE, $_*0x10000+0xFFFF)} 0..16);
for my $point (@noncharacters) {
    my $label=sprintf('U+%04X',$point);my $text=chr($point);
    my $ok=eval {$db->do('INSERT INTO scalar_bind_probe VALUES (?)',undef,$text);1};
    ok($ok,"$label noncharacter can be written");
    my $read=eval {$db->selectrow_array('SELECT value FROM scalar_bind_probe ORDER BY rowid DESC LIMIT 1')};
    ok(defined($read) && $read eq $text,"$label noncharacter round-trips exactly");
}
my $valid_sth=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');
$valid_sth->bind_param(1,chr(0xFDD0));
ok(eval {$valid_sth->execute;1},'valid bound noncharacter is accepted');
my $valid_batch=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');
ok(eval {$valid_batch->execute_array({},[chr(0xFDD0),chr(0x10FFFF)]);1},'valid batch values are accepted');
my $valid_callback=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');
my @valid_tuples=([chr(0xFDD0)],[chr(0x10FFFF)]);
ok(eval {$valid_callback->execute_for_fetch(sub {shift @valid_tuples});1},'valid callback values are accepted');
my $before_batch=$db->selectrow_array('SELECT count(*) FROM scalar_bind_probe');
my $mixed=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');
ok(!eval {$mixed->execute_array({},['valid',$bad_scalar]);1},'mixed batch rejects invalid scalar before execution');
is($db->selectrow_array('SELECT count(*) FROM scalar_bind_probe'),$before_batch,'mixed batch commits no preceding values');
my $mixed_callback=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');
my @mixed_tuples=(['valid'],[$bad_scalar]);
ok(!eval {$materials->_transaction(sub {$mixed_callback->execute_for_fetch(sub {shift @mixed_tuples})});1},'invalid callback tuple aborts protected transaction');
is($db->selectrow_array('SELECT count(*) FROM scalar_bind_probe'),$before_batch,'protected callback transaction rolls back preceding tuple');
my $array_callback=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');
my @invalid_tuple=([$bad_scalar]);
ok(!eval {$array_callback->execute_array({ArrayTupleFetch=>sub {shift @invalid_tuple}});1},'ArrayTupleFetch callback rejects invalid scalar');
is($db->selectrow_array('SELECT count(*) FROM scalar_bind_probe'),$before_batch,'invalid ArrayTupleFetch callback stores no value');
my $source=$db->prepare(q{SELECT CAST(X'EDA080' AS TEXT)});$source->execute;
my $dest=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');
ok(!eval {$dest->execute_array({ArrayTupleFetch=>$source});1},'ArrayTupleFetch statement rejects invalid stored scalar');
is($db->selectrow_array('SELECT count(*) FROM scalar_bind_probe'),$before_batch,'invalid source statement stores no value');
my $blob_sth=$db->prepare('INSERT INTO scalar_bind_probe VALUES (?)');
$blob_sth->bind_param(1,pack('H*','00ff80'),DBI::SQL_BLOB());
$blob_sth->execute;
is(unpack('H*',$db->selectrow_array('SELECT value FROM scalar_bind_probe ORDER BY rowid DESC LIMIT 1')),'00ff80','binary bind stays binary');

for my $point (0xD800,0xDFFF,0x110000,0x7FFFFFFF) {
    my $label=sprintf('U+%04X',$point); my $invalid=chr($point);
    my $before_rows=$db->selectrow_array('SELECT count(*) FROM academy_teaching_materials');
    my $before_audit=$db->selectrow_array('SELECT count(*) FROM academy_material_audit');
    my $created=eval {$materials->create(administrator_id=>1,lesson_id=>1,kind=>'solution',title_bs=>'Title',title_en=>'Title',body_bs=>$invalid,body_en=>'Text')};
    ok(!defined($created),"$label create rejected");
    is($db->selectrow_array('SELECT count(*) FROM academy_teaching_materials'),$before_rows,"$label create commits no material");
    is($db->selectrow_array('SELECT count(*) FROM academy_material_audit'),$before_audit,"$label create commits no audit record");
    if (defined $created) {
        $db->do('DELETE FROM academy_material_audit WHERE material_id=?',undef,$created);
        $db->do('DELETE FROM academy_teaching_materials WHERE id=?',undef,$created);
    }
    my $update=eval {$materials->update(administrator_id=>1,material_id=>100,expected_revision=>1,title_bs=>'Title',title_en=>'Title',body_bs=>$invalid,body_en=>'Text');1};
    ok(!$update,"$label update rejected");
    is($db->selectrow_array('SELECT count(*) FROM academy_material_audit'),$before_audit,"$label update commits no audit record");
    if ($update) {
        $db->do(q{DELETE FROM academy_material_audit WHERE material_id=100 AND action='update'});
        $db->do(q{UPDATE academy_teaching_materials SET title_bs='Staro',title_en='Existing',body_bs=CAST(X'EFB790' AS TEXT),body_en=CAST(X'EFB790' AS TEXT),status='published',revision=1 WHERE id=100});
    }
}
for my $hex (qw(EDA080 EDBFBF F4908080 FF C0AF F09F)) {
    $db->do("UPDATE academy_teaching_materials SET body_bs=CAST(X'$hex' AS TEXT) WHERE id=100");
    ok(!eval {$materials->detail(administrator_id=>1,material_id=>100);1},"malformed stored $hex rejected on detail");
    my $unavailable=0;
    my $partial=eval {$materials->for_professor(professor_id=>2,lesson_id=>1,language=>'bs',unavailable=>\$unavailable)};
    is_deeply([map {$_->{id}} @{$partial||[]}],\@ids,"malformed stored $hex excluded while every healthy Bosnian item remains");
    ok($unavailable,"malformed stored $hex reports an unavailable item");
    my $en_unavailable=0;
    my $english=eval {$materials->for_professor(professor_id=>2,lesson_id=>1,language=>'en',unavailable=>\$en_unavailable)};
    is_deeply([map {$_->{id}} @{$english||[]}],[100,@ids],"malformed Bosnian $hex leaves all English items available");
    ok(!$en_unavailable,"malformed Bosnian $hex does not report unavailable English");
    $db->do(q{UPDATE academy_teaching_materials SET body_bs=CAST(X'EFB790' AS TEXT) WHERE id=100});
    my $safe=eval {$materials->for_professor(professor_id=>2,lesson_id=>1,language=>'bs')};
    ok($safe && @$safe==1+@points,"list recovers with all other rows after $hex repair");
}
for my $hex (qw(EDA080 F4908080)) {
    ok(!eval {my $n=scalar $db->selectrow_array("SELECT 1,CAST(X'$hex' AS TEXT)");1},"$hex rejected in unreturned scalar query column");
    ok(!eval {my $s=$db->prepare("SELECT CAST(X'$hex' AS TEXT),1");$s->execute;my $n=scalar $s->fetchrow_array;1},"$hex rejected in unreturned scalar fetch column");
}
my $binary=$db->selectrow_array(q{SELECT X'00FF00'});
is(unpack('H*',$binary),'00ff00','binary data is not treated as malformed text');
$_->finish for ($valid_sth,$valid_batch,$valid_callback,$mixed,$mixed_callback,$array_callback,$source,$dest,$blob_sth);
$db->disconnect;
done_testing;
