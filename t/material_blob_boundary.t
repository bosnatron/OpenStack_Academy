use strict;
use warnings;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::TeachingMaterials;
my $dir=tempdir(CLEANUP=>1);my $path="$dir/blob.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'professor','active')});
$db->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(2,'verified',1,1)});
$db->do('INSERT INTO academy_lessons(id,position) VALUES(1,1)');
my $m=Academy::TeachingMaterials->new(dbh=>$db);
sub item { $m->create(administrator_id=>1,lesson_id=>1,kind=>'teaching',title_bs=>'Čas',title_en=>'Lesson',body_bs=>'Tekst 🍎',body_en=>'Text') }
my $healthy=item();$m->set_status(administrator_id=>1,material_id=>$healthy,expected_revision=>1,status=>'published');
for my $field (qw(title_bs body_bs title_en body_en)) {
 my $lang=substr($field,-2);my $other=$lang eq 'bs'?'en':'bs';
 for my $hex (qw(EDA080 F4908080 FF)) {
  my $id=item();my $case="$field $hex";
  $db->do("UPDATE academy_teaching_materials SET $field=CAST(X'$hex' AS BLOB) WHERE id=?",undef,$id);
  ok(!eval {$m->detail(administrator_id=>1,material_id=>$id);1},"$case malformed blob detail rejected");
  ok(!eval {$m->set_status(administrator_id=>1,material_id=>$id,expected_revision=>1,status=>'published');1},"$case malformed blob publication rejected");
  is_deeply($db->selectrow_arrayref("SELECT status,revision,hex($field),typeof($field) FROM academy_teaching_materials WHERE id=?",undef,$id),['draft',1,$hex,'blob'],"$case publication left state and bytes unchanged");
  is($db->selectrow_array("SELECT count(*) FROM academy_material_audit WHERE material_id=? AND action='publish'",undef,$id),0,"$case no publication audit");
  $db->do(q{UPDATE academy_teaching_materials SET status='published' WHERE id=?},undef,$id);
  my $missing=0;my $rows=$m->for_professor(professor_id=>2,lesson_id=>1,language=>$lang,unavailable=>\$missing);
  is_deeply([map {$_->{id}} @$rows],[$healthy],"$case affected language retains healthy record");is($missing,1,"$case affected language has notice");
  $missing=0;$rows=$m->for_professor(professor_id=>2,lesson_id=>1,language=>$other,unavailable=>\$missing);
  is_deeply([map {$_->{id}} @$rows],[$healthy,$id],"$case other language retains both records");is($missing,0,"$case other language has no notice");
  ok($m->set_status(administrator_id=>1,material_id=>$id,expected_revision=>1,status=>'withdrawn'),"$case authorized withdrawal succeeds");
  is_deeply($db->selectrow_arrayref("SELECT status,revision,hex($field),typeof($field) FROM academy_teaching_materials WHERE id=?",undef,$id),['withdrawn',2,$hex,'blob'],"$case withdrawal preserves bytes and type");
 }
}
for my $sample (['436166C3A9','Café'],['EFB790',chr(0xFDD0)],['F48FBFBF',chr(0x10FFFF)]) {
 my ($hex,$text)=@$sample;my $valid=item();
 $db->do("UPDATE academy_teaching_materials SET body_bs=CAST(X'$hex' AS BLOB) WHERE id=?",undef,$valid);
 my $detail=$m->detail(administrator_id=>1,material_id=>$valid);
 is($detail->{body_bs},$text,"valid Unicode blob $hex remains readable as the exact characters");
 ok($m->set_status(administrator_id=>1,material_id=>$valid,expected_revision=>1,status=>'published'),"valid Unicode blob $hex can be published");
 my $notice=0;my $list=$m->for_professor(professor_id=>2,lesson_id=>1,language=>'bs',unavailable=>\$notice);
 is($list->[-1]{body},$text,"valid Unicode blob $hex survives publication and readback");is($notice,0,"valid Unicode blob $hex is not marked unavailable");
}
$db->disconnect;done_testing;
