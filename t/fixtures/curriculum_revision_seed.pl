use strict;use warnings;use DBI;use Academy::Migrations;use Academy::Password qw(hash_password);use Academy::CourseSetup;use Academy::Assessment;
my $path=$ENV{ACADEMY_DB} // die 'fixture database required'; die 'database already exists' if -e $path; Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $d=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do('PRAGMA foreign_keys=ON');
for my $id (1..6){$d->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(?,1)',undef,$id)}
for my $r ([1,'administrator'],[2,'learner'],[3,'learner'],[4,'learner'],[4,'professor'],[5,'learner'],[5,'professor'],[6,'administrator']){$d->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(?,?,'active')},undef,@$r)}
for my $id (2..5){$d->do('INSERT INTO academy_learners(id) VALUES(?)',undef,$id)}
for my $id (4,5){$d->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(?,'verified',1,1)},undef,$id)}
my $hash=hash_password('fictional-passphrase-123');for my $v ([1,'fixture-ceo'],[2,'fixture-student-one'],[3,'fixture-student-two'],[4,'fixture-professor'],[5,'fixture-other-professor'],[6,'fixture-admin']) {$d->do('INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(?,?,?,?)',undef,$v->[0],$v->[1],$v->[1].'@example.test',$hash)}
Academy::CourseSetup->new(dbh=>$d)->initialize(administrator_id=>1);
for my $pair ([10,4],[11,5]) {$d->do(q{INSERT INTO academy_classes(id,professor_id,school,city,grade,academic_year,language,course,capacity) VALUES(?,?,'Fictional School','City','A','2026/2027','en','Course',20)},undef,@$pair)}
for my $id (2,3){$d->do('INSERT INTO academy_class_members(class_id,learner_id) VALUES(10,?)',undef,$id);$d->do(q{INSERT INTO academy_invitations(class_id,token_digest,expires_at,state,used_by) VALUES(10,?,9999999999,'used',?)},undef,sprintf('%064d',$id),$id)}
for my $n (1..10){$d->do(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(1,?,?,?,?,?,?,?,?,?,?,1,1)},undef,"Pitanje $n","Question $n",('a','a','b','b','c','c','d','d'))}
$d->do('UPDATE academy_lessons SET assessment_enabled=1 WHERE id=1');my $a=Academy::Assessment->new(dbh=>$d);
for my $learner (2,3){my $id=$a->start_attempt(learner_id=>$learner,lesson_id=>1,class_id=>10);$a->read_attempt(learner_id=>$learner,attempt_id=>$id,language=>'en');for my $i(1..10){$a->answer(learner_id=>$learner,attempt_id=>$id,sequence=>$i,choice=>($i<=8?1:2))}$a->grade(learner_id=>$learner,attempt_id=>$id)}
$d->disconnect;print "fictional browser fixture ready\n";
