use strict;
use warnings;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::TeachingMaterials;
use Academy::AdminInventory;

my $dir=tempdir(CLEANUP=>1);my $path="$dir/paging.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $d=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
$d->do('PRAGMA foreign_keys=ON');
$d->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
$d->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'professor','active')});
$d->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(2,'verified',1,1)});
$d->do('INSERT INTO academy_lessons(id,position) VALUES(1,1),(2,2)');
my $m=Academy::TeachingMaterials->new(dbh=>$d);my $inv=Academy::AdminInventory->new(dbh=>$d);
for my $id (1..102) {
    $d->do(q{INSERT INTO academy_teaching_materials(id,lesson_id,kind,title_bs,title_en,body_bs,body_en,status,revision) VALUES(?,?,?,?,?,?,?,'published',?)},undef,
      $id,$id<=100?1:2,$id%2?'teaching':'solution',"BS $id Č", "EN $id", "Sadržaj $id 🍎", "Body $id",$id);
}
for my $entry ([1,'title_bs'],[50,'body_bs'],[51,'title_en'],[99,'body_en'],[100,'body_bs'],[101,'title_bs'],[102,'body_bs']) {
    $d->do("UPDATE academy_teaching_materials SET $entry->[1]=CAST(X'FF' AS TEXT) WHERE id=?",undef,$entry->[0]);
}
my $n=0;my $bs=$m->for_professor(professor_id=>2,lesson_id=>1,language=>'bs',unavailable=>\$n);
is_deeply([map {$_->{id}} @$bs],[grep {$_!=1 && $_!=50 && $_!=100} 1..100],'first, page-edge and last Bosnian damaged rows are omitted');
is($n,3,'Bosnian unavailable count matches only affected lesson');
my ($fiftyone)=grep {$_->{id}==51} @$bs;
ok($fiftyone && $fiftyone->{title} eq 'BS 51 Č' && $fiftyone->{body} eq 'Sadržaj 51 🍎' && $fiftyone->{revision}==51,'unaffected translation retains exact content and revision');
$n=0;my $en=$m->for_professor(professor_id=>2,lesson_id=>1,language=>'en',unavailable=>\$n);
is_deeply([map {$_->{id}} @$en],[grep {$_!=51 && $_!=99} 1..100],'English list excludes only its damaged rows');
is($n,2,'English unavailable count is independent');
$n=0;my $none=$m->for_professor(professor_id=>2,lesson_id=>2,language=>'bs',unavailable=>\$n);
is_deeply($none,[],'all-damaged selected language returns no content');is($n,2,'all-damaged list still reports unavailability');
ok(!eval {$m->for_professor(professor_id=>2,lesson_id=>2,language=>'bs');1},'legacy caller without a notice receives an explicit error when all rows are damaged');
$n=0;my $both=$m->for_professor(professor_id=>2,lesson_id=>2,language=>'en',unavailable=>\$n);
is_deeply([map {$_->{id}} @$both],[101,102],'unaffected language remains available for all damaged-other-language rows');is($n,0,'unaffected language has no unavailable notice');
my @all;
for my $after (0,50,100) {
    my $page=$inv->list(administrator_id=>1,kind=>'materials',after_id=>$after);
    is(scalar @$page,$after==100?2:50,"inventory page after $after retains complete page");
    push @all,@$page;
}
is_deeply([map {$_->{id}} @all],[1..102],'inventory cursor preserves all IDs in order across page boundaries');
is_deeply([map {$_->{id}} grep {$_->{unavailable}} @all],[1,50,51,99,100,101,102],'inventory identifies all and only damaged items');
my ($broken)=grep {$_->{id}==1} @all;
ok(!defined($broken->{title_bs}) && $broken->{title_en} eq 'EN 1' && $broken->{status} eq 'published' && $broken->{revision}==1,'broken title is withheld while recovery metadata and healthy title remain');
$d->disconnect;

for my $encoding (qw(UTF-16le UTF-16be)) {
    my $p="$dir/$encoding.sqlite";my $seed=DBI->connect("dbi:SQLite:dbname=$p",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
    $seed->do("PRAGMA encoding='$encoding'");$seed->do('CREATE TABLE encoding_anchor(id INTEGER)');$seed->disconnect;
    Academy::Migrations->apply(database_path=>$p,migration_dir=>'migrations');
    my $db=DBI->connect("dbi:SQLite:dbname=$p",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
    $db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
    $db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'professor','active')});
    $db->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(2,'verified',1,1)});$db->do('INSERT INTO academy_lessons(id,position) VALUES(1,1)');
    my $mm=Academy::TeachingMaterials->new(dbh=>$db);my $ii=Academy::AdminInventory->new(dbh=>$db);
    my $id=$mm->create(administrator_id=>1,lesson_id=>1,kind=>'teaching',title_bs=>'Čas',title_en=>'Lesson',body_bs=>'Tekst '.chr(0xFDD0).' '.chr(0x1F34E),body_en=>'Text');
    $mm->set_status(administrator_id=>1,material_id=>$id,expected_revision=>1,status=>'published');
    my $flag=0;my $rows=$mm->for_professor(professor_id=>2,lesson_id=>1,language=>'bs',unavailable=>\$flag);
    ok(@$rows==1 && $rows->[0]{body} eq 'Tekst '.chr(0xFDD0).' '.chr(0x1F34E) && !$flag,"$encoding preserves valid noncharacter and emoji");
    my $pages=$ii->list(administrator_id=>1,kind=>'materials',after_id=>0);
    ok(@$pages==1 && $pages->[0]{title_bs} eq 'Čas' && !$pages->[0]{unavailable},"$encoding inventory preserves healthy titles");
    my $bad_hex=$encoding eq 'UTF-16le'?'00D8':'D800';
    $db->do("UPDATE academy_teaching_materials SET body_bs=CAST(X'$bad_hex' AS TEXT) WHERE id=?",undef,$id);
    $flag=0;$rows=$mm->for_professor(professor_id=>2,lesson_id=>1,language=>'bs',unavailable=>\$flag);
    ok(!@$rows && $flag==1,"$encoding withholds an invalid surrogate and reports it");
    $flag=0;$rows=$mm->for_professor(professor_id=>2,lesson_id=>1,language=>'en',unavailable=>\$flag);
    ok(@$rows==1 && $rows->[0]{body} eq 'Text' && !$flag,"$encoding retains unaffected translation");
    $pages=$ii->list(administrator_id=>1,kind=>'materials',after_id=>0);
    ok(@$pages==1 && $pages->[0]{unavailable},"$encoding inventory identifies damaged material");
    ok($mm->set_status(administrator_id=>1,material_id=>$id,expected_revision=>2,status=>'withdrawn'),"$encoding damaged record can be withdrawn");
    is($db->selectrow_array('SELECT hex(CAST(body_bs AS BLOB)) FROM academy_teaching_materials WHERE id=?',undef,$id),$bad_hex,"$encoding withdrawal leaves stored bytes unchanged");
    $db->disconnect;
}
done_testing;
