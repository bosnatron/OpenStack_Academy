use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::AchievementCatalog;
use Academy::Migrations;
use Academy::CourseSetup;

my @order=qw(linux.safe_start linux.pathfinder vim.text_editor tmux.session_manager lynx.terminal_explorer perl.first_programs cpan.module_explorer git.version_keeper web.local_server database.builder dancer2.web_app_builder);
is_deeply([map {$_->{id}} @{Academy::AchievementCatalog->competencies}],\@order,'catalog follows approved order using stable IDs');
my $dir=tempdir(CLEANUP=>1);my $db=DBI->connect("dbi:SQLite:dbname=$dir/old.sqlite",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1,sqlite_allow_multiple_statements=>1});
$db->do('PRAGMA foreign_keys=ON');
for my $file (sort glob('migrations/0[0-2][0-9]_*.sql')) {
    next if $file =~ m{/02[89]_};
    open my $fh,'<:raw',$file or die $!;local $/;my $sql=<$fh>;close $fh;$db->do($sql);
}
$db->do(q{INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1),(3,1)});
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active'),(2,'learner','active'),(3,'professor','active')});
$db->do('INSERT INTO academy_learners(id) VALUES(2)');
for my $i (1..11) {$db->do('INSERT INTO academy_lessons(id,position,student_available,assessment_enabled) VALUES(?,?,?,?)',undef,100+$i,$i,$i==1?1:0,0)}
for my $i (1..10) {$db->do('UPDATE academy_lessons SET next_lesson_id=? WHERE id=?',undef,101+$i,100+$i)}
# Deliberately permuted bindings establish that identity comes from bindings,
# not old positions or numerical lesson IDs.
my @binding_ids=(101,102,103,104,105,108,109,111,106,107,110);
for my $i (0..10) {$db->do('INSERT INTO academy_competency_bindings(competency_id,lesson_id) VALUES(?,?)',undef,$order[$i],$binding_ids[$i])}
$db->do('INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(2,108,1)');
$db->do(q{INSERT INTO academy_classes(id,professor_id,school,city,grade,academic_year,language,course,capacity) VALUES(5,3,'Fictional','City','A','2026/2027','en','Course',10)});
$db->do(q{INSERT INTO assessment_questions(id,lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(15,108,'P','Q','a','a','b','b','c','c','d','d',1,1)});
$db->do(q{INSERT INTO assessment_attempts(id,learner_id,lesson_id,class_id,state,score,result,graded_at) VALUES(17,2,108,5,'graded',8,'PASS',1)});
$db->do(q{INSERT INTO assessment_attempt_items(attempt_id,sequence,question_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,selected_choice) VALUES(17,1,15,'P','Q','a','a','b','b','c','c','d','d',1,1)});
$db->do(q{INSERT INTO academy_teaching_materials(id,lesson_id,kind,title_bs,title_en,body_bs,body_en,status) VALUES(23,108,'teaching','Naslov','Title','Tekst','Text','published')});
$db->do(q{INSERT INTO academy_practical_rubrics(id,competency_id,version,instructions_bs,instructions_en,status,authored_by,approved_by,approved_at) VALUES(19,'perl.first_programs',1,'Rad','Work','approved',1,1,1)});
$db->do(q{INSERT INTO academy_practical_submissions(id,competency_id,rubric_id,learner_id,class_id,submitted_work,status,reviewed_by,reviewed_at) VALUES(21,'perl.first_programs',19,2,5,'Example','approved',3,1)});
$db->do(q{INSERT INTO academy_achievements(learner_id,competency_id,submission_id,assessment_attempt_id) VALUES(2,'perl.first_programs',21,17)});
$db->do(q{INSERT INTO academy_authenticated_sessions(id_digest,account_id,generation,issued_at,last_seen) VALUES('old',2,0,1,1)});
my @preserved=qw(academy_accounts academy_account_roles academy_learners academy_classes academy_progress academy_study_sessions assessment_questions assessment_attempts assessment_attempt_items academy_teaching_materials academy_practical_rubrics academy_practical_submissions academy_achievements academy_achievement_medals academy_authenticated_sessions);
my %before=map {$_=>$db->selectall_arrayref("SELECT * FROM $_ ORDER BY rowid")} @preserved;
sub sql_file {my ($name)=@_;open my $f,'<:raw',$name or die $!;local $/;my $s=<$f>;close $f;return $s}
$db->do('BEGIN IMMEDIATE');$db->do(sql_file('migrations/028_curriculum_order.sql'));$db->do(sql_file('migrations/029_first_login_wisdom.sql'));$db->do('COMMIT');
my $rows=$db->selectall_arrayref(q{SELECT b.competency_id,l.id,l.position,l.next_lesson_id FROM academy_lessons l JOIN academy_competency_bindings b ON b.lesson_id=l.id ORDER BY l.position},{Slice=>{}});
is_deeply([map {$_->{competency_id}} @$rows],\@order,'migration orders by competency identity');
is_deeply([map {$_->{id}} @$rows],\@binding_ids,'lesson identities are preserved');
for my $i (0..9) {is($rows->[$i]{next_lesson_id},$rows->[$i+1]{id},'successor follows new order')}
ok(!defined $rows->[-1]{next_lesson_id},'final lesson has no successor');
is($db->selectrow_array('SELECT unlocked FROM academy_progress WHERE learner_id=2 AND lesson_id=108'),1,'existing progress stays with same lesson ID');
for my $table (@preserved) {is_deeply($db->selectall_arrayref("SELECT * FROM $table ORDER BY rowid"),$before{$table},"$table records survive unchanged")}
is($db->selectrow_array("SELECT position FROM academy_lessons WHERE id=(SELECT lesson_id FROM academy_competency_bindings WHERE competency_id='perl.first_programs')"),6,'Perl assessment and award still point to Perl in its new position');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_learner_first_login WHERE account_id=2'),1,'prior session suppresses a repeat first-login message');
my $partial=DBI->connect("dbi:SQLite:dbname=$dir/partial.sqlite",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1,sqlite_allow_multiple_statements=>1});$partial->do('PRAGMA foreign_keys=ON');
for my $file (sort glob('migrations/0[0-2][0-9]_*.sql')) {next if $file =~ m{/02[89]_};$partial->do(sql_file($file))}
$partial->do('INSERT INTO academy_lessons(id,position) VALUES(1,1)');
$partial->do('BEGIN IMMEDIATE');ok(!eval {$partial->do(sql_file('migrations/028_curriculum_order.sql'));1},'incomplete unbound course is rejected');$partial->do('ROLLBACK');
is($partial->selectrow_array('SELECT position FROM academy_lessons WHERE id=1'),1,'rejected migration preserves original position');
$partial->disconnect;$db->disconnect;
my $fresh="$dir/fresh.sqlite";Academy::Migrations->apply(database_path=>$fresh,migration_dir=>'migrations');
my $d=DBI->connect("dbi:SQLite:dbname=$fresh",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do('PRAGMA foreign_keys=ON');$d->do(q{INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1)});$d->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'administrator','active')});
is(Academy::CourseSetup->new(dbh=>$d)->initialize(administrator_id=>1),11,'new course initializes');
my $new=$d->selectcol_arrayref('SELECT b.competency_id FROM academy_lessons l JOIN academy_competency_bindings b ON b.lesson_id=l.id ORDER BY l.position');is_deeply($new,\@order,'new course uses approved order');$d->disconnect;
done_testing;
