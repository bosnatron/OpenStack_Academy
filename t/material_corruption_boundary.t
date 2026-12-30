use strict;
use warnings;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use JSON::PP ();
use Academy::Migrations;
use Academy::TeachingMaterials;
use Academy::AdminInventory;
use Academy::Administrator;

my $dir=tempdir(CLEANUP=>1);my $path="$dir/material.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
sub connect_db {
    my $d=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
    $d->do('PRAGMA foreign_keys=ON');$d->do('PRAGMA busy_timeout=0');return $d;
}
my $db=connect_db();
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1),(3,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'professor','active'),(3,'learner','active')});
$db->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(2,'verified',1,1)});
$db->do('INSERT INTO academy_lessons(id,position) VALUES(1,1),(2,2)');
my $m=Academy::TeachingMaterials->new(dbh=>$db);my $inventory=Academy::AdminInventory->new(dbh=>$db);
my $admin=Academy::Administrator->new(dbh=>$db,max_age=>600,idle_timeout=>120,clock=>sub{1000});
my $admin_session={account_id=>1,generation=>0,issued_at=>900,last_seen=>950};
sub create_material {
    my (%extra)=@_;return $m->create(administrator_id=>1,lesson_id=>1,kind=>'teaching',title_bs=>'Čas',title_en=>'Lesson',body_bs=>'Rješenje 🍎',body_en=>'Text',%extra);
}
my @healthy;
for (1..2) {my $id=create_material();$m->set_status(administrator_id=>1,material_id=>$id,expected_revision=>1,status=>'published');push @healthy,$id}
my @prior_damaged;
my $restarted=q{use DBI;use JSON::PP;use Academy::TeachingMaterials;my($p,$l)=@ARGV;my $d=DBI->connect("dbi:SQLite:dbname=$p",q{},q{},{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do('PRAGMA foreign_keys=ON');my $m=Academy::TeachingMaterials->new(dbh=>$d);my $n=0;my $r=$m->for_professor(professor_id=>2,lesson_id=>1,language=>$l,unavailable=>\$n);print JSON::PP::encode_json({ids=>[map {$_->{id}} @$r],unavailable=>$n?1:0})};
for my $field (qw(title_bs body_bs title_en body_en)) {
    my $lang=substr($field,-2);my $other=$lang eq 'bs'?'en':'bs';
    for my $hex (qw(EDA080 F4908080 FF)) {
        my $label="$field $hex";my $id=create_material();
        $db->do("UPDATE academy_teaching_materials SET $field=CAST(X'$hex' AS TEXT) WHERE id=?",undef,$id);
        ok(!eval {$m->detail(administrator_id=>1,material_id=>$id);1},"$label unreadable detail rejected");
        ok(!eval {$m->set_status(administrator_id=>1,material_id=>$id,expected_revision=>1,status=>'published');1},"$label publication rejected");
        my $state=$db->selectrow_hashref("SELECT status,revision,hex($field) AS value FROM academy_teaching_materials WHERE id=?",undef,$id);
        is_deeply($state,{status=>'draft',revision=>1,value=>$hex},"$label draft, revision and bytes preserved");
        is($db->selectrow_array("SELECT count(*) FROM academy_material_audit WHERE material_id=? AND action='publish'",undef,$id),0,"$label has no publish audit");
        # Independently seed a previously published damaged row.
        $db->do(q{UPDATE academy_teaching_materials SET status='published' WHERE id=?},undef,$id);
        my $missing=0;my $badrows=eval {$m->for_professor(professor_id=>2,lesson_id=>1,language=>$lang,unavailable=>\$missing)};
        is_deeply([map {$_->{id}} @{$badrows||[]}],\@healthy,"$label affected language keeps healthy IDs in order");
        my $title=$lang eq 'bs'?'Čas':'Lesson';my $body=$lang eq 'bs'?'Rješenje 🍎':'Text';
        is_deeply([map {[$_->{title},$_->{body},$_->{revision}]} @{$badrows||[]}],[map {[$title,$body,2]} @healthy],"$label affected language keeps exact healthy content and revisions");
        ok($missing,"$label affected language reports missing material");
        my $other_missing=0;my $goodrows=eval {$m->for_professor(professor_id=>2,lesson_id=>1,language=>$other,unavailable=>\$other_missing)};
        is_deeply([map {$_->{id}} @{$goodrows||[]}],[@healthy,$id],"$label unaffected language keeps all IDs");
        my $other_title=$other eq 'bs'?'Čas':'Lesson';my $other_body=$other eq 'bs'?'Rješenje 🍎':'Text';
        is_deeply([map {[$_->{title},$_->{body},$_->{revision}]} @{$goodrows||[]}],[map({[$other_title,$other_body,2]} @healthy),[$other_title,$other_body,1]],"$label unaffected language keeps exact content and revisions");
        ok(!$other_missing,"$label unaffected language reports no missing material");
        my $page=eval {$inventory->list(administrator_id=>1,kind=>'materials',after_id=>0)};
        my ($row)=grep {$_->{id}==$id} @{$page||[]};
        ok($row && $row->{unavailable} && $row->{revision}==1 && $row->{status} eq 'published',"$label admin inventory identifies damaged row with withdrawal metadata");
        my $preview=eval {$m->preview(administrator_id=>1,lesson_id=>1,language=>$lang)};
        my @expected_preview=(@healthy,map {$_->[0]} grep {$_->[1] ne $lang} @prior_damaged);
        is_deeply([map {$_->{id}} @{$preview||[]}],\@expected_preview,"$label admin preview preserves every readable material");
        my $admin_preview=eval {$admin->preview_materials(session=>$admin_session,lesson_id=>1,language=>$lang)};
        ok($admin_preview && $admin_preview->{unavailable},"$label administrator preview reports unavailable material");
        my $fresh='';my $pid=open(my $child,'-|',$^X,'-Ilib','-e',$restarted,$path,$lang);
        if ($pid) {local $/;$fresh=<$child>//'';close $child}
        my $parsed=eval {JSON::PP::decode_json($fresh)};
        ok($parsed && $parsed->{unavailable} && join(',',@{$parsed->{ids}}) eq join(',',@healthy),"$label fresh process preserves healthy list and notice");
        my $fresh_other='';my $other_pid=open(my $other_child,'-|',$^X,'-Ilib','-e',$restarted,$path,$other);
        if ($other_pid) {local $/;$fresh_other=<$other_child>//'';close $other_child}
        my $other_parsed=eval {JSON::PP::decode_json($fresh_other)};
        ok($other_parsed && !$other_parsed->{unavailable} && join(',',@{$other_parsed->{ids}}) eq join(',',@healthy,$id),"$label fresh process preserves unaffected language");
        my $withdraw=eval {$m->set_status(administrator_id=>1,material_id=>$id,expected_revision=>1,status=>'withdrawn');1};
        ok($withdraw,"$label damaged published material can be withdrawn");
        my $after=$db->selectrow_hashref("SELECT status,revision,hex($field) AS value FROM academy_teaching_materials WHERE id=?",undef,$id);
        is_deeply($after,{status=>'withdrawn',revision=>2,value=>$hex},"$label withdrawal preserves bytes and increments once");
        is($db->selectrow_array("SELECT count(*) FROM academy_material_audit WHERE material_id=? AND action='withdraw'",undef,$id),1,"$label withdrawal recorded once");
        ok(!eval {$m->set_status(administrator_id=>1,material_id=>$id,expected_revision=>2,status=>'published');1},"$label republication rejected");
        for my $l (qw(bs en)) {my $rows=eval {$m->for_professor(professor_id=>2,lesson_id=>1,language=>$l)};is_deeply([map {$_->{id}} @{$rows||[]}],\@healthy,"$label $l list after withdrawal")}
        push @prior_damaged,[$id,$lang];
    }
}
my $draft=create_material();
$db->do(q{CREATE TRIGGER fail_material_audit BEFORE INSERT ON academy_material_audit WHEN NEW.action='publish' BEGIN SELECT RAISE(ABORT,'audit fault'); END});
ok(!eval {$m->set_status(administrator_id=>1,material_id=>$draft,expected_revision=>1,status=>'published');1},'audit failure rejects publication');
is_deeply($db->selectrow_hashref('SELECT status,revision FROM academy_teaching_materials WHERE id=?',undef,$draft),{status=>'draft',revision=>1},'audit failure rolls back publication and revision');
is($db->selectrow_array("SELECT count(*) FROM academy_material_audit WHERE material_id=? AND action='publish'",undef,$draft),0,'audit failure leaves no publication audit');
$db->do('DROP TRIGGER fail_material_audit');
my $other=connect_db();my $other_m=Academy::TeachingMaterials->new(dbh=>$other);my $concurrent;
$m->_transaction(sub {$concurrent=eval {$other_m->set_status(administrator_id=>1,material_id=>$draft,expected_revision=>1,status=>'published');1};1});
ok(!$concurrent,'concurrent writer cannot pass protected lock');
ok($m->set_status(administrator_id=>1,material_id=>$draft,expected_revision=>1,status=>'published'),'fresh authorized publication succeeds');
ok(!eval {$other_m->set_status(administrator_id=>1,material_id=>$draft,expected_revision=>1,status=>'withdrawn');1},'stale revision is rejected');
is($db->selectrow_array("SELECT count(*) FROM academy_material_audit WHERE material_id=? AND action='publish'",undef,$draft),1,'one successful publication produces one audit');
my ($edit_during_lock,$withdraw_during_lock);
$m->_transaction(sub {
    $edit_during_lock=eval {$other_m->update(administrator_id=>1,material_id=>$draft,expected_revision=>2,title_bs=>'Čas',title_en=>'Lesson',body_bs=>'Rješenje',body_en=>'Text');1};
    $withdraw_during_lock=eval {$other_m->set_status(administrator_id=>1,material_id=>$draft,expected_revision=>2,status=>'withdrawn');1};
    1;
});
ok(!$edit_during_lock && !$withdraw_during_lock,'simultaneous edit and withdrawal cannot pass the protected lock');
is_deeply($db->selectrow_hashref('SELECT status,revision FROM academy_teaching_materials WHERE id=?',undef,$draft),{status=>'published',revision=>2},'blocked concurrent mutations leave status and revision unchanged');
ok($m->set_status(administrator_id=>1,material_id=>$draft,expected_revision=>2,status=>'withdrawn'),'healthy material can be withdrawn');
ok($m->set_status(administrator_id=>1,material_id=>$draft,expected_revision=>3,status=>'published'),'healthy material can be republished');
is_deeply($db->selectrow_hashref('SELECT status,revision FROM academy_teaching_materials WHERE id=?',undef,$draft),{status=>'published',revision=>4},'republication increments the revision once');
is($db->selectrow_array("SELECT count(*) FROM academy_material_audit WHERE material_id=? AND action='publish'",undef,$draft),2,'republication records one additional audit');
ok(!eval {$m->set_status(administrator_id=>1,material_id=>$draft,expected_revision=>3,status=>'withdrawn');1},'pre-republication revision cannot withdraw the material');
$other->disconnect;
ok(!eval {$inventory->list(administrator_id=>3,kind=>'materials',after_id=>0);1},'learner cannot inspect inventory');
ok(!eval {$m->for_professor(professor_id=>3,lesson_id=>1,language=>'bs');1},'learner cannot inspect professor materials');
$db->do('ALTER TABLE academy_teaching_materials RENAME TO deliberately_unavailable_materials');
ok(!eval {$m->for_professor(professor_id=>2,lesson_id=>1,language=>'bs');1},'database failure is not returned as an empty list');
$db->disconnect;
done_testing;
