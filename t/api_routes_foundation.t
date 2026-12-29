use strict;
use warnings;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Cwd qw(getcwd);
use HTTP::Request::Common;
use HTTP::Cookies;
use Plack::Test;
use JSON::PP ();
use Encode qw(decode FB_CROAK);
our ($fixture_dir,$database);
BEGIN {
    $fixture_dir=tempdir(CLEANUP=>1);$database="$fixture_dir/routes.sqlite";
    require Academy::Migrations;
    Academy::Migrations->apply(database_path=>$database,migration_dir=>'migrations');
    my $root=getcwd();
    open my $config,'>',"$fixture_dir/config.yml" or die $!;
    print $config <<"YAML";
appname: Web
appdir: '$root'
canonical_site_url: 'https://www.example.test'
session: DBIC
academy_foundation:
  session_max_age: 600
  session_idle_timeout: 120
  report_font_path: '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
engines:
  session:
    DBIC:
      db_connection_name: default
      is_http_only: 1
      cookie_same_site: Lax
plugins:
  DBIC:
    default:
      dsn: 'dbi:SQLite:dbname=$database'
      schema_class: Academy::Schema
      options:
        on_connect_do: ['PRAGMA foreign_keys = ON']
YAML
    close $config;$ENV{DANCER_CONFDIR}=$fixture_dir;$ENV{PERLACADEMY_FOUNDATION_MODE}=1;
}
use Web;
use Academy::Portal;
use Academy::ApiRoutes;
use Academy::TeachingMaterials;
use DBI;
my $db=DBI->connect("dbi:SQLite:dbname=$database",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1),(2,1),(3,1),(4,1),(5,1)');
$db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(1,'learner','active'),(2,'learner','active'),(3,'professor','active'),(4,'administrator','active'),(5,'professor','active')});
$db->do('INSERT INTO academy_learners(id) VALUES(1),(2)');
# Prior positive controls use explicitly approved fictional learners.
$db->do(q{INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES (1,'approved',1,1),(2,'approved',1,1)});
$db->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at) VALUES(3,'verified',4,1),(5,'verified',4,1)});
$db->do(q{INSERT INTO academy_classes(id,professor_id,school,city,grade,academic_year,language,course,capacity)
 VALUES(1,3,'School A','Mostar','I-1','2026/2027','bs','Linux',20),(2,5,'School B','Sarajevo','I-2','2026/2027','en','Linux',20)});
$db->do('INSERT INTO academy_lessons(id,position,student_available) VALUES(1,1,1)');
$db->do('INSERT INTO academy_progress(learner_id,lesson_id,unlocked) VALUES(2,1,0)');
my $materials=Academy::TeachingMaterials->new(dbh=>$db);
my $material=$materials->create(administrator_id=>4,lesson_id=>1,kind=>'solution',title_bs=>'Čas',title_en=>'Lesson',body_bs=>'Rješenje <script>tekst</script>',body_en=>'Fictional solution');
$materials->set_status(administrator_id=>4,material_id=>$material,expected_revision=>1,status=>'published');
my %opts=(dbh=>$db,max_age=>600,idle_timeout=>120);
my $registry=Academy::SessionRegistry->new(%opts);
my $other_db=DBI->connect("dbi:SQLite:dbname=$fixture_dir/other.sqlite",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
$other_db->do('PRAGMA foreign_keys=ON');
ok(!eval {Academy::ApiRoutes->install(portal=>Academy::Portal->new(%opts,dbh=>$other_db));1},'mismatched portal and session databases are rejected');
$other_db->disconnect;
{
    package RouteFixture;
    use Dancer2 appname=>'Web';
    our $registry=$registry;
    get '/__fixture/sign-in/:account/:chess' => sub {
        app->change_session_id;
        my $id=route_parameters->get('account');my $now=time;
        $registry->register(session_id=>session->id,context=>{account_id=>$id,generation=>0,issued_at=>$now,last_seen=>$now});
        session academy_unlocked => route_parameters->get('chess') eq 'yes' ? 1 : 0;
        return 'fixture';
    };
    get '/__fixture/chess' => sub {session academy_unlocked=>1;return 'fixture'};
    get '/__fixture/revoke' => sub {$registry->revoke(session_id=>session->id);return 'fixture'};
}
my $test=Plack::Test->create(Web->to_app);
sub request_with {
    my ($jar,$path)=@_;my $request=GET "http://localhost$path";$jar->add_cookie_header($request);
    my $response=$test->request($request);$jar->extract_cookies($response);return $response;
}
my $anon=HTTP::Cookies->new;
is(request_with($anon,'/academy/api/progress')->code,403,'anonymous visitor cannot read learner progress');
is($test->request(POST 'http://localhost/academy/api/login',Content=>[])->code,404,'local authentication route is absent without its explicit opt-in');
request_with($anon,'/__fixture/chess');
is(request_with($anon,'/academy/api/progress')->code,403,'chess gate alone is insufficient for progress');
my $one=HTTP::Cookies->new;request_with($one,'/__fixture/sign-in/1/no');
is(request_with($one,'/academy/api/progress')->code,403,'signed-in learner must pass the chess gate');
request_with($one,'/__fixture/chess');
my $progress=request_with($one,'/academy/api/progress?learner_id=2');
is($progress->code,200,'chess-cleared learner can read progress');
is(JSON::PP::decode_json($progress->content)->{lessons}[0]{unlocked},1,'request cannot substitute another learner identity');
like($progress->header('Cache-Control') // '',qr/no-store/i,'private progress is not cached');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_progress WHERE learner_id=1'),0,'progress read creates no lesson progress record');
is(request_with($one,'/academy/api/classes')->code,403,'learner cannot list professor classes');
is(request_with($one,'/academy/api/materials/1')->code,403,'learner cannot read professor material');
is(request_with($one,'/academy/api/professor/lessons')->code,403,'learner cannot access professor lesson list');
is(request_with($one,'/academy/api/admin/materials/1')->code,404,'administrator detail route is not installed in the API-only fixture');
my $two=HTTP::Cookies->new;request_with($two,'/__fixture/sign-in/2/yes');
is(JSON::PP::decode_json(request_with($two,'/academy/api/progress')->content)->{lessons}[0]{unlocked},0,'second learner sees their own explicit lock');
request_with($one,'/__fixture/revoke');
is(request_with($one,'/academy/api/progress')->code,403,'revoked session cannot read progress');
my $professor=HTTP::Cookies->new;request_with($professor,'/__fixture/sign-in/3/yes');
my $classes=request_with($professor,'/academy/api/classes');
is_deeply(JSON::PP::decode_json(request_with($professor,'/academy/api/professor/lessons')->content),[{id=>1,position=>1}],'verified professor sees lesson identities without student records');
is($classes->code,200,'verified professor can read their own class list');
is_deeply([map {$_->{id}} @{JSON::PP::decode_json($classes->content)}],[1],'class route does not disclose another professor class');
my $material_response=request_with($professor,'/academy/api/materials/1?language=bs');
is($material_response->code,200,'verified professor can read published material');
is(JSON::PP::decode_json($material_response->content)->[0]{body},'Rješenje <script>tekst</script>','material JSON preserves Bosnian plain text');
like($material_response->header('Content-Type') // '',qr!application/json!i,'materials are served as JSON');
is(lc($material_response->header('X-Content-Type-Options') // ''),'nosniff','material response prevents content sniffing');
is(request_with($professor,'/academy/api/materials/1?language=xx')->code,403,'unsupported material language is rejected');
is(request_with($professor,'/academy/api/progress')->code,403,'professor without learner role cannot read learner progress');
my $blocked=POST 'http://localhost/academy/api/classes/create',Content=>[school=>'Example',city=>'Mostar',grade=>'I-3',academic_year=>'2026/2027',language=>'bs',course=>'Linux',capacity=>20];
$professor->add_cookie_header($blocked);
is($test->request($blocked)->code,403,'class mutation is denied without the trusted CSRF marker');
# The marker here represents a successful wrapper check; real middleware is
# independently exercised by csrf_web_foundation.t and auth_web_foundation.t.
my $webapp=Web->to_app;
my $checked=Plack::Test->create(sub {$_[0]->{'academy.csrf_checked'}=1;return $webapp->(@_)});
sub checked_post {
    my ($jar,$path,$values)=@_;my $request=POST "http://localhost$path",Content=>$values;
    $jar->add_cookie_header($request);my $response=$checked->request($request);$jar->extract_cookies($response);return $response;
}
my $create=checked_post($professor,'/academy/api/classes/create',[school=>'Example',city=>'Mostar',grade=>'I-3',academic_year=>'2026/2027',language=>'bs',course=>'Linux',capacity=>20,professor_id=>5]);
is($create->code,200,'verified professor creates a fictional class through the checked route');
my $new_class=JSON::PP::decode_json($create->content);
is($db->selectrow_array('SELECT professor_id FROM academy_classes WHERE id=?',undef,$new_class),3,'supplied professor identity cannot replace the session identity');
my $outsider=HTTP::Cookies->new;request_with($outsider,'/__fixture/sign-in/5/yes');
my ($class_revision)=$db->selectrow_array('SELECT revision FROM academy_classes WHERE id=?',undef,$new_class);
is(checked_post($outsider,'/academy/api/classes/archive',[class_id=>$new_class,expected_revision=>$class_revision])->code,403,'another professor cannot archive this class');
is(checked_post($two,'/academy/api/classes/archive',[class_id=>$new_class,expected_revision=>$class_revision])->code,403,'learner cannot archive a class');
my $expiry=time+3600;
my $issued=checked_post($professor,'/academy/api/classes/invitations/issue',[class_id=>$new_class,expires_at=>$expiry]);
is($issued->code,200,'professor issues a fictional invitation');
my $invitation=JSON::PP::decode_json($issued->content);
like($invitation->{token} // '',qr/\A[0-9a-f]{64}\z/,'issued invitation returns a one-time bearer token');
my $join=checked_post($two,'/academy/api/classes/join',[token=>$invitation->{token}]);
is($join->code,200,'learner joins using the invitation');
is(checked_post($two,'/academy/api/classes/join',[token=>$invitation->{token}])->code,403,'used invitation cannot be reused');
my $listing=request_with($professor,"/academy/api/classes/$new_class/invitations");
is($listing->code,200,'professor lists own invitations');
unlike($listing->content,qr/\Q$invitation->{token}\E|token_digest/,'invitation list never returns a token or digest');
is(request_with($outsider,"/academy/api/classes/$new_class/report")->code,403,'another professor cannot obtain the class report');
is(request_with($professor,"/academy/api/classes/$new_class/report")->code,200,'class owner can obtain a class report');
$db->do('UPDATE academy_classes SET school=? WHERE id=?',undef,'=2+2',$new_class);
my $csv=request_with($professor,"/academy/api/classes/$new_class/export/csv?language=bs");
is($csv->code,200,'class owner downloads CSV');
like($csv->header('Content-Type') // '',qr!text/csv!,'CSV has the expected media type');
like($csv->header('Content-Disposition') // '',qr/attachment; filename="class-\d+\.csv"/,'CSV has a safe attachment name');
like(decode('UTF-8',$csv->content,FB_CROAK),qr/'=2\+2/,'CSV protects spreadsheet formula cells');
is(request_with($outsider,"/academy/api/classes/$new_class/export/csv")->code,403,'another professor cannot export the class');
is(request_with($two,"/academy/api/classes/$new_class/export/csv")->code,403,'learner cannot export the class');
is(request_with($professor,"/academy/api/classes/$new_class/export/html")->code,403,'unsupported export format is rejected');
SKIP: {
    skip 'configured Unicode test font is unavailable',2 unless -r '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
    my $pdf=request_with($professor,"/academy/api/classes/$new_class/export/pdf?language=en");
    is($pdf->code,200,'class owner downloads PDF');
    like($pdf->content,qr/\A%PDF-/,'download is a PDF byte stream');
}
my $learner=HTTP::Cookies->new;request_with($learner,'/__fixture/sign-in/1/yes');
is(request_with($learner,'/academy/practice')->code,200,'authorized learner opens practice page');
is(request_with($two,'/academy/practice')->code,403,'learner with a locked lesson cannot open practice');
is(checked_post($two,'/academy/api/practice/terminal',[input=>'whoami',language=>'en'])->code,403,'locked learner cannot call practice API');
my $practice=checked_post($learner,'/academy/api/practice/terminal',[input=>'whoami',language=>'en']);
is_deeply(JSON::PP::decode_json($practice->content),{simulated=>1,accepted=>1,output=>'terra'},'practice returns predefined output');
my $sentinel="$fixture_dir/shell-executed";
my $unsafe=checked_post($learner,'/academy/api/practice/terminal',[input=>"\$(touch $sentinel)",language=>'en']);
is(JSON::PP::decode_json($unsafe->content)->{accepted},0,'arbitrary shell syntax is rejected as unknown practice input');
ok(!-e $sentinel,'practice input did not execute a shell command');
my $practice_without=POST 'http://localhost/academy/api/practice/terminal',Content=>[input=>'whoami',language=>'en'];$learner->add_cookie_header($practice_without);
is($test->request($practice_without)->code,403,'practice requires trusted CSRF marker');
is(checked_post($learner,'/academy/api/assessment/start',[lesson_id=>1])->code,403,'disabled assessment stays unavailable');
$db->do('UPDATE academy_lessons SET assessment_enabled=1 WHERE id=1');
my $question=$db->prepare(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved) VALUES(1,?,?,?,?,?,?,?,?,?,?,1,1)});
for my $n (1..10) {$question->execute("Pitanje $n","Question $n",'A bs','A en','B bs','B en','C bs','C en','D bs','D en')}
my $started=checked_post($learner,'/academy/api/assessment/start',[lesson_id=>1,learner_id=>2]);
is($started->code,200,'learner starts a fictional enabled assessment');
my $attempt=JSON::PP::decode_json($started->content);
is($db->selectrow_array('SELECT learner_id FROM assessment_attempts WHERE id=?',undef,$attempt),1,'request cannot choose another attempt owner');
is(JSON::PP::decode_json(checked_post($learner,'/academy/api/assessment/start',[lesson_id=>1])->content),$attempt,'refresh resumes the same open attempt');
my $no_present=POST 'http://localhost/academy/api/assessment/present',Content=>[attempt_id=>$attempt,language=>'en'];$learner->add_cookie_header($no_present);
is($test->request($no_present)->code,403,'presentation without the CSRF marker is rejected');
is(checked_post($two,'/academy/api/assessment/present',[attempt_id=>$attempt,language=>'en'])->code,403,'another learner cannot read an attempt');
my $present=checked_post($learner,'/academy/api/assessment/present',[attempt_id=>$attempt,language=>'bs']);
is($present->code,200,'learner can present their own questions');
my $bs=JSON::PP::decode_json($present->content);
is(scalar @{$bs->{questions}},10,'learner receives ten questions');
unlike($present->content,qr/correct_choice|password_hash/,'presentation excludes answer keys and credentials');
my $english=JSON::PP::decode_json(checked_post($learner,'/academy/api/assessment/present',[attempt_id=>$attempt,language=>'en'])->content);
is_deeply([map {$_->{sequence}} @{$english->{questions}}],[map {$_->{sequence}} @{$bs->{questions}}],'language switch preserves the selected questions');
is(checked_post($learner,'/academy/api/assessment/grade',[attempt_id=>$attempt])->code,403,'incomplete attempt cannot be graded');
for my $n (1..10) {
 is(checked_post($learner,'/academy/api/assessment/answer',[attempt_id=>$attempt,sequence=>$n,choice=>$n<=8?1:2])->code,200,"fictional answer $n is stored");
}
my $graded=checked_post($learner,'/academy/api/assessment/grade',[attempt_id=>$attempt]);
is_deeply(JSON::PP::decode_json($graded->content),{score=>8,result=>'PASS'},'server grades eight correct answers as PASS');
is(checked_post($learner,'/academy/api/assessment/answer',[attempt_id=>$attempt,sequence=>1,choice=>1])->code,403,'graded attempt cannot be changed');
$db->disconnect;
done_testing;
