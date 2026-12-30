use strict;use warnings;use utf8;use Test::More;use File::Temp qw(tempdir);use DBI;use Encode ();use Academy::Migrations;use Academy::TeachingMaterials;
my $dir=tempdir(CLEANUP=>1);
sub expected_bytes {
 my($enc,$s)=@_;return Encode::encode('utf8',$s,Encode::FB_CROAK()|Encode::LEAVE_SRC()) if $enc eq 'UTF-8';my @u;
 for my $c (unpack('U*',$s)) {if($c<=0xffff){push @u,$c}else{my $n=$c-0x10000;push @u,0xd800+($n>>10),0xdc00+($n&1023)}}
 return pack($enc eq 'UTF-16le'?'v*':'n*',@u);
}
for my $enc (qw(UTF-8 UTF-16le UTF-16be)) {
 my $path="$dir/$enc.sqlite";my $d=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do("PRAGMA encoding='$enc'");$d->do('CREATE TABLE encoding_anchor(id INTEGER)');$d->disconnect;
 Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');$d=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do('PRAGMA foreign_keys=ON');
 $d->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1)');$d->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'professor','active')});$d->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(2,'verified',1,1)});$d->do('INSERT INTO academy_lessons(id,position) VALUES(1,1)');
 my $m=Academy::TeachingMaterials->new(dbh=>$d);my @names=qw(title_bs title_en body_bs body_en);my @values=("Čas \x{FFFE}","Lesson \x{FFFF}","Tekst \x{FFFD} 🍎","Text a\x{030C} \x{10FFFF}");
 my %fields;@fields{@names}=@values;
 my $id=$m->create(administrator_id=>1,lesson_id=>1,kind=>'teaching',%fields);
 my $sql='SELECT status,revision,'.join(',',map {"typeof($_),hex(CAST($_ AS BLOB))"} @names).' FROM academy_teaching_materials WHERE id=?';
 my @check=('draft',1,map {('text',uc unpack('H*',expected_bytes($enc,$_)))} @values);
 is_deeply($d->selectrow_arrayref($sql,undef,$id),\@check,"$enc create retains all four exact TEXT fields");
 ok($m->set_status(administrator_id=>1,material_id=>$id,expected_revision=>1,status=>'published'),"$enc valid material publishes");
 my $read=$m->detail(administrator_id=>1,material_id=>$id);is_deeply([@$read{@names}],\@values,"$enc valid detail preserves all scalar values");
 my @updated=reverse @values;@fields{@names}=@updated;ok($m->update(administrator_id=>1,material_id=>$id,expected_revision=>2,%fields),"$enc valid edit succeeds");
 @check=('draft',3,map {('text',uc unpack('H*',expected_bytes($enc,$_)))} @updated);is_deeply($d->selectrow_arrayref($sql,undef,$id),\@check,"$enc edit retains all four exact TEXT fields");
 ok($m->set_status(administrator_id=>1,material_id=>$id,expected_revision=>3,status=>'published'),"$enc valid edited material republishes");
 for my $sample ("\x{FEFF}A","\x{FFFE}A","\x{FFFF}A",pack('C',0xE9)) {
  my %control=map {$_=>$sample} @names;
  my $control_id=$m->create(administrator_id=>1,lesson_id=>1,kind=>'teaching',%control);
  my @expected=('draft',1,map {('text',uc unpack('H*',expected_bytes($enc,$sample)))} @names);
  is_deeply($d->selectrow_arrayref($sql,undef,$control_id),\@expected,"$enc leading scalar or unflagged character retains exact bytes");
  my $got=$m->detail(administrator_id=>1,material_id=>$control_id);
  is_deeply([@$got{@names}],[($sample)x4],"$enc leading scalar or unflagged character reads back exactly");
 }
 for my $field (@names) {
  my $row_count=$d->selectrow_array('SELECT count(*) FROM academy_teaching_materials');my $audit_count=$d->selectrow_array('SELECT count(*) FROM academy_material_audit');
  $d->do("CREATE TRIGGER force_bad_create AFTER INSERT ON academy_teaching_materials BEGIN UPDATE academy_teaching_materials SET $field='tampered' WHERE id=NEW.id; END");
  my $err='';eval {$m->create(administrator_id=>1,lesson_id=>1,kind=>'teaching',%fields);1} or $err=$@;
  like($err,qr/material write verification failed/,"$enc create $field mismatch is rejected");
  is($d->selectrow_array('SELECT count(*) FROM academy_teaching_materials'),$row_count,"$enc create $field rollback removes row");
  is($d->selectrow_array('SELECT count(*) FROM academy_material_audit'),$audit_count,"$enc create $field rollback removes audit");
  ok($d->sqlite_get_autocommit,"$enc create $field leaves no transaction open");$d->do('DROP TRIGGER force_bad_create');
  my $before=$d->selectrow_arrayref($sql,undef,$id);my $aud=$d->selectrow_array('SELECT count(*) FROM academy_material_audit WHERE material_id=?',undef,$id);
  $d->do("CREATE TRIGGER force_bad_edit AFTER UPDATE OF title_bs,title_en,body_bs,body_en ON academy_teaching_materials WHEN NEW.id=$id BEGIN UPDATE academy_teaching_materials SET $field='tampered' WHERE id=NEW.id; END");
  $err='';eval {$m->update(administrator_id=>1,material_id=>$id,expected_revision=>4,%fields);1} or $err=$@;
  like($err,qr/material write verification failed/,"$enc edit $field mismatch is rejected");
  is_deeply($d->selectrow_arrayref($sql,undef,$id),$before,"$enc edit $field rollback preserves all fields, status and revision");
  is($d->selectrow_array('SELECT count(*) FROM academy_material_audit WHERE material_id=?',undef,$id),$aud,"$enc edit $field rollback preserves audit");
  ok($d->sqlite_get_autocommit,"$enc edit $field leaves no transaction open");$d->do('DROP TRIGGER force_bad_edit');
 }
 $d->disconnect;
}
done_testing;
