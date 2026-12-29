use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use JSON::PP qw(decode_json);
use Academy::Assessment;

my $dir=tempdir(CLEANUP=>1);
my $path="$dir/academy-test.sqlite";
sub connect_db { my $h=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1}); $h->do('PRAGMA foreign_keys=ON'); return $h }
my $db=connect_db();
open my $fh,'<','migrations/001_assessment_foundation.sql' or die $!;
local $/;my $sql=<$fh>;close $fh;$sql =~ s/^--[^\n]*\n//mg;$db->do($_) for grep {/\S/} split /;/,$sql;
open my $revision_fh,'<','migrations/018_question_revision_audit.sql' or die $!;my $revision_sql=<$revision_fh>;close $revision_fh;$db->do($_) for grep {/\S/} split /;/,$revision_sql;
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1)');
$db->do("INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'learner','active')");
$db->do('INSERT INTO academy_learners(id) VALUES(1)');

# Additional schema and approval fixtures required by current admission policy.
{ open my $f,'<','migrations/002_school_foundation.sql' or die $!; local $/; my $sql=<$f>; close $f; $sql =~ s/^--[^\n]*\n//mg; $db->do($_) for grep {/\S/} split /;/,$sql; }
{ open my $f,'<','migrations/025_independent_admission.sql' or die $!; local $/; my $sql=<$f>; close $f; $sql =~ s/^--[^\n]*\n//mg; $db->do($_) for grep {/\S/} split /;/,$sql; }
$db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES (1,'approved',1,1)});

$db->do('INSERT INTO academy_lessons(id,position,assessment_enabled,student_available) VALUES(1,1,1,1)');
$db->do('INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(1,1,1)');
my $q=$db->prepare(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(1,?,?,?,?,?,?,?,?,?,?,1,1)});
for my $n (1..10) {$q->execute("Pitanje $n","Question $n",'a','a','b','b','c','c','d','d')}
my $engine=Academy::Assessment->new(dbh=>$db);
my $id=$engine->start_attempt(learner_id=>1,lesson_id=>1);
$engine->read_attempt(learner_id=>1,attempt_id=>$id,language=>'bs');
$engine->answer(learner_id=>1,attempt_id=>$id,sequence=>1,choice=>1);
undef $engine; undef $q; $db->disconnect; undef $db;
my $program=q{use strict; use warnings; use DBI; use JSON::PP; use Academy::Assessment; my($file,$id)=@ARGV; my $d=DBI->connect("dbi:SQLite:dbname=$file",q{},q{},{RaiseError=>1,PrintError=>0}); $d->do("PRAGMA foreign_keys=ON"); my $e=Academy::Assessment->new(dbh=>$d); print JSON::PP->new->encode({attempt=>$e->start_attempt(learner_id=>1,lesson_id=>1),data=>$e->read_attempt(learner_id=>1,attempt_id=>$id,language=>"en")});};
open my $child,'-|',$^X,'-Ilib','-e',$program,$path,$id or die $!;
my $output=<$child>; close $child or die 'subprocess failed';
my $data=decode_json($output);
is($data->{attempt},$id,'fresh Perl process resumes the same attempt');
is($data->{data}{questions}[0]{selected_choice},1,'fresh process reads persisted answer');
is(scalar @{$data->{data}{questions}},10,'fresh process recovers ten questions');
ok(!exists $data->{data}{questions}[0]{correct_choice},'fresh process still withholds answer key');
done_testing;
