use strict;
use warnings;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::TeachingMaterials;

my $dir=tempdir(CLEANUP=>1);
for my $encoding (qw(UTF-16le UTF-16be)) {
 my $path="$dir/$encoding.sqlite";
 sub open_db {my ($p)=@_;my $d=DBI->connect("dbi:SQLite:dbname=$p",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do('PRAGMA foreign_keys=ON');return $d}
 my $seed=open_db($path);$seed->do("PRAGMA encoding='$encoding'");$seed->do('CREATE TABLE encoding_anchor(id INTEGER)');$seed->disconnect;
 Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
 my $d=open_db($path);$d->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');
 $d->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'professor','active')});
 $d->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(2,'verified',1,1)});
 my @bad=$encoding eq 'UTF-16le' ? qw(00D8 00DC 00D84100) : qw(D800 DC00 D8000041);
 my $lesson=0;
 for my $field (qw(title_bs title_en body_bs body_en)) {
  for my $hex (@bad) {
   $lesson++;$d->do('INSERT INTO academy_lessons(id,position) VALUES(?,?)',undef,$lesson,$lesson);
   my $m=Academy::TeachingMaterials->new(dbh=>$d);
   my %input=(administrator_id=>1,lesson_id=>$lesson,kind=>'teaching',title_bs=>'Čas',title_en=>'Lesson',body_bs=>'Tekst 🍎',body_en=>'Text');
   my $healthy=$m->create(%input);$m->set_status(administrator_id=>1,material_id=>$healthy,expected_revision=>1,status=>'published');
   my $id=$m->create(%input);$d->do("UPDATE academy_teaching_materials SET $field=CAST(X'$hex' AS TEXT) WHERE id=?",undef,$id);
   my $label="$encoding $field $hex";
   my $dd=open_db($path);my $detail=Academy::TeachingMaterials->new(dbh=>$dd);ok(!eval {$detail->detail(administrator_id=>1,material_id=>$id);1},"$label detail rejects malformed stored text");$dd->disconnect;
   my $pd=open_db($path);my $publisher=Academy::TeachingMaterials->new(dbh=>$pd);ok(!eval {$publisher->set_status(administrator_id=>1,material_id=>$id,expected_revision=>1,status=>'published');1},"$label publication rejected");$pd->disconnect;
   my $verify=open_db($path);is_deeply($verify->selectrow_arrayref("SELECT status,revision,hex(CAST($field AS BLOB)),typeof($field) FROM academy_teaching_materials WHERE id=?",undef,$id),['draft',1,$hex,'text'],"$label bytes, status and revision preserved");
   is($verify->selectrow_array("SELECT count(*) FROM academy_material_audit WHERE material_id=? AND action='publish'",undef,$id),0,"$label no publication audit");
   $verify->do(q{UPDATE academy_teaching_materials SET status='published',revision=1 WHERE id=?},undef,$id);$verify->disconnect;
   my $rd=open_db($path);my $reader=Academy::TeachingMaterials->new(dbh=>$rd);my $lang=substr($field,-2);my $other=$lang eq 'bs'?'en':'bs';
   my $missing=0;my $rows=$reader->for_professor(professor_id=>2,lesson_id=>$lesson,language=>$lang,unavailable=>\$missing);
   is_deeply([map {$_->{id}} @$rows],[$healthy],"$label affected read preserves healthy item");is($missing,1,"$label affected read reports damage");
   $missing=0;$rows=$reader->for_professor(professor_id=>2,lesson_id=>$lesson,language=>$other,unavailable=>\$missing);
   is_deeply([map {$_->{id}} @$rows],[$healthy,$id],"$label other language retains both items");is($missing,0,"$label other language remains available");
   ok($reader->set_status(administrator_id=>1,material_id=>$id,expected_revision=>1,status=>'withdrawn'),"$label withdrawal succeeds");
   is_deeply($rd->selectrow_arrayref("SELECT status,revision,hex(CAST($field AS BLOB)) FROM academy_teaching_materials WHERE id=?",undef,$id),['withdrawn',2,$hex],"$label withdrawal preserves bytes");$rd->disconnect;
  }
 }
 $lesson++;$d->do('INSERT INTO academy_lessons(id,position) VALUES(?,?)',undef,$lesson,$lesson);
 my $m=Academy::TeachingMaterials->new(dbh=>$d);my $good=$m->create(administrator_id=>1,lesson_id=>$lesson,kind=>'teaching',title_bs=>"Čas \x{FFFD}",title_en=>'Lesson',body_bs=>"Tekst \x{FDD0} \x{10FFFF}",body_en=>'Text');
 is($m->detail(administrator_id=>1,material_id=>$good)->{title_bs},"Čas \x{FFFD}","$encoding real U+FFFD remains readable");
 ok($m->set_status(administrator_id=>1,material_id=>$good,expected_revision=>1,status=>'published'),"$encoding valid replacement and noncharacters publish");
 $d->disconnect;
}
done_testing;
