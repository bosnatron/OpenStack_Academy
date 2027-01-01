package Academy::AdminRoutes;
use strict;
use warnings;
use Dancer2 appname=>'Web';
use Dancer2::Plugin::DBIC;
use JSON::PP ();
use Academy::SQLiteCompat ();

# Explicit administrator preview routes. Every request rechecks the active
# server-side administrator role; no student progress or attempts are made.
sub install {
    my ($class)=@_;
    my $dbh=schema('default')->storage->dbh;
    my $allowed=sub {
        response_header 'Cache-Control'=>'no-store';
        return Academy::ApiRoutes->administrator_authorized(session->id);
    };
    my $preview_allowed=sub {
        response_header 'Cache-Control'=>'no-store';
        return Academy::ApiRoutes->administrator_ceo_authorized(session->id);
    };
    get '/academy/admin' => sub {
        unless ($allowed->()) {status 403;return 'Access unavailable'}
        my $summary=eval {Academy::ApiRoutes->administrator_summary(session->id)};
        unless ($summary) {status 503;return 'Dashboard unavailable'}
        my $visitor_enabled=defined($ENV{ACADEMY_VISITOR_DB}) && length($ENV{ACADEMY_VISITOR_DB});
        my $page_views;
        if ($visitor_enabled) {
            $page_views=eval {require Academy::VisitorActivity;Academy::VisitorActivity->read_page_view_count($ENV{ACADEMY_VISITOR_DB})};
        }
        return template 'AcademyAdmin',{admin_access=>1,admin_authenticated=>1,ceo_access=>$preview_allowed->(),summary=>$summary->{data},visitor_enabled=>$visitor_enabled,visitor_available=>defined($page_views),page_views=>$page_views,choice_numbers=>[1,2,3,4]};
    };
    get '/academy/api/admin/inventory/:kind' => sub {
        response_header 'X-Content-Type-Options'=>'nosniff';content_type 'application/json';
        unless ($allowed->()) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        my $kind=route_parameters->get('kind');my $after=query_parameters->get('after') // 0;
        my $result=eval {Academy::ApiRoutes->administrator_inventory(session->id,$kind,$after)};
        unless ($result) {status 400;return JSON::PP::encode_json({error=>'inventory unavailable'})}
        return JSON::PP::encode_json($result->{data});
    };
    get '/academy/api/admin/materials/:id' => sub {
        response_header 'X-Content-Type-Options'=>'nosniff';content_type 'application/json';
        unless ($allowed->()) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        my $result=eval {Academy::ApiRoutes->administrator_material_detail(session->id,route_parameters->get('id'))};
        unless ($result) {status 403;return JSON::PP::encode_json({error=>'material unavailable'})}
        return JSON::PP::encode_json($result->{data});
    };
    get '/academy/api/admin/rubrics' => sub {
        response_header 'X-Content-Type-Options'=>'nosniff';content_type 'application/json';
        unless ($preview_allowed->()) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        my $result=eval {Academy::ApiRoutes->administrator_operation(session->id,'list_rubrics',{})};
        unless ($result) {status 403;return JSON::PP::encode_json({error=>'rubrics unavailable'})}
        return JSON::PP::encode_json($result->{data});
    };
    my @writes=(
      ['/academy/api/admin/course/initialize','initialize_course',[]],
      ['/academy/api/admin/professors/verify','set_professor_verification',[qw(professor_id expected_status expected_generation status)]],
      ['/academy/api/admin/administrators/role','set_administrator_role',[qw(target_id expected_status expected_generation status)]],
      ['/academy/api/admin/accounts/active','set_account_active',[qw(target_id expected_active expected_generation active)]],
      ['/academy/api/admin/admission','set_independent_admission',[qw(learner_id expected_revision status)]],
      ['/academy/api/admin/classes/active','set_class_active',[qw(class_id expected_active expected_revision active)]],
      ['/academy/api/admin/classes/update','update_class',[qw(class_id expected_revision school city grade academic_year language course capacity)]],
      ['/academy/api/admin/invitations/revoke','revoke_class_invitation',[qw(class_id invitation_id)]],
      ['/academy/api/admin/questions/create','create_question',[qw(lesson_id prompt_bs prompt_en choice1_bs choice1_en choice2_bs choice2_en choice3_bs choice3_en choice4_bs choice4_en correct_choice)]],
      ['/academy/api/admin/questions/update','update_question',[qw(question_id expected_revision prompt_bs prompt_en choice1_bs choice1_en choice2_bs choice2_en choice3_bs choice3_en choice4_bs choice4_en correct_choice)]],
      ['/academy/api/admin/questions/approval','set_question_approval',[qw(question_id expected_revision approved)]],
      ['/academy/api/admin/lessons/timing','set_lesson_timing',[qw(lesson_id expected_revision expected_study_wait expected_answer_wait study_wait_seconds answer_wait_seconds)]],
      ['/academy/api/admin/lessons/assessment','set_first_assessment',[qw(lesson_id expected_enabled expected_revision enabled)]],
      ['/academy/api/admin/materials/create','create_material',[qw(lesson_id kind title_bs title_en body_bs body_en)]],
      ['/academy/api/admin/materials/update','update_material',[qw(material_id expected_revision title_bs title_en body_bs body_en)]],
      ['/academy/api/admin/materials/publish','publish_material',[qw(material_id expected_revision)]],
      ['/academy/api/admin/materials/withdraw','withdraw_material',[qw(material_id expected_revision)]],
      ['/academy/api/admin/rubrics/create','create_rubric',[qw(competency_id instructions_bs instructions_en)]],
      ['/academy/api/admin/rubrics/update','update_rubric',[qw(rubric_id expected_revision instructions_bs instructions_en)]],
      ['/academy/api/admin/rubrics/approve','approve_rubric',[qw(rubric_id expected_revision)]],
      ['/academy/api/admin/rubrics/withdraw','withdraw_rubric',[qw(rubric_id expected_revision)]],
    );
    for my $entry (@writes) {
        my ($path,$operation,$fields)=@$entry;
        post $path => sub {
            response_header 'Cache-Control'=>'no-store';response_header 'X-Content-Type-Options'=>'nosniff';content_type 'application/json';
            unless (request->env->{'academy.csrf_checked'} && $allowed->()) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
            my $input=eval {+{map {$_=>Academy::SQLiteCompat::decode_form_value(body_parameters->get($_))} @$fields}};
            unless ($input) {status 403;return JSON::PP::encode_json({error=>'operation unavailable'})}
            my $result=eval {Academy::ApiRoutes->administrator_operation(session->id,$operation,$input)};
            unless ($result) {status 403;return JSON::PP::encode_json({error=>'operation unavailable'})}
            return JSON::PP::encode_json($result->{data});
        };
    }
    get '/academy/api/admin/preview/assessment/:position' => sub {
        response_header 'X-Content-Type-Options'=>'nosniff';content_type 'application/json';
        unless ($preview_allowed->()) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        my $position=route_parameters->get('position');my $language=query_parameters->get('language') // 'bs';
        unless (defined($position) && $position =~ /\A(?:[1-9]|10|11)\z/ && ($language eq 'bs' || $language eq 'en')) {status 404;return JSON::PP::encode_json({error=>'preview unavailable'})}
        my ($lesson)=$dbh->selectrow_array('SELECT id FROM academy_lessons WHERE position=?',undef,$position);
        unless ($lesson) {status 404;return JSON::PP::encode_json({error=>'preview unavailable'})}
        my $result=eval {Academy::ApiRoutes->administrator_preview_questions(session->id,$lesson,$language)};
        unless ($result) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        return JSON::PP::encode_json($result->{data});
    };
    get '/academy/admin/preview/assessment/:position' => sub {
        unless ($preview_allowed->()) {status 403;return 'Access unavailable'}
        my $position=route_parameters->get('position');
        unless (defined($position) && $position =~ /\A(?:[1-9]|10|11)\z/) {status 404;return 'Preview unavailable'}
        my ($lesson)=$dbh->selectrow_array('SELECT id FROM academy_lessons WHERE position=?',undef,$position);
        my $questions=[];
        if ($lesson) {
            my $result=eval {Academy::ApiRoutes->administrator_preview_bilingual(session->id,$lesson)};
            unless ($result) {status 403;return 'Access unavailable'}
            $questions=$result->{data};
        }
        return template 'AcademyAssessmentPreview',{admin_access=>1,admin_authenticated=>1,questions=>$questions,previous_page=>'/academy/admin'};
    };
    get '/academy/admin/preview/1/:distribution' => sub {
        unless ($preview_allowed->()) {status 403;return 'Access unavailable'}
        my $distribution=route_parameters->get('distribution');
        my %pages=(slackware=>'SlackwareGuide',debian=>'DebianGuide');
        unless (exists $pages{$distribution}) {status 404;return 'Preview unavailable'}
        return template $pages{$distribution},{admin_access=>1,admin_authenticated=>1,linux_choice=>1,previous_page=>'/academy/admin/preview/1'};
    };
    get '/academy/admin/preview/9/:server' => sub {
        unless ($preview_allowed->()) {status 403;return 'Access unavailable'}
        my $server=route_parameters->get('server');
        my %pages=(apache=>'ApacheGuide',nginx=>'NginxGuide');
        unless (defined($server) && exists $pages{$server}) {status 404;return 'Preview unavailable'}
        return template $pages{$server},{admin_access=>1,admin_authenticated=>1,admin_preview=>1,previous_page=>'/academy/admin/preview/9'};
    };
    get '/academy/admin/preview/10/:database' => sub {
        unless ($preview_allowed->()) {status 403;return 'Access unavailable'}
        my $database=route_parameters->get('database');
        my %pages=(mariadb=>'MariaDBGuide',mysql=>'MySQLGuide');
        unless (defined($database) && exists $pages{$database}) {status 404;return 'Preview unavailable'}
        return template $pages{$database},{admin_access=>1,admin_authenticated=>1,admin_preview=>1,previous_page=>'/academy/admin/preview/10'};
    };
    get '/academy/admin/preview/:position' => sub {
        unless ($preview_allowed->()) {status 403;return 'Access unavailable'}
        my $position=route_parameters->get('position');
        my %pages=(1=>'LinuxChoice',2=>'Step02',3=>'Step03',4=>'TmuxGuide',5=>'LynxGuide',6=>'Step06',7=>'Step07',8=>'Step09',9=>'Step04',10=>'Step05',11=>'Step08');
        unless (defined($position) && exists $pages{$position}) {status 404;return 'Preview unavailable'}
        my $previous=$position > 1 ? '/academy/admin/preview/'.($position-1) : '/academy/admin';
        my $next=$position < 11 ? '/academy/admin/preview/'.($position+1) : undef;
        return template $pages{$position},{admin_access=>1,admin_authenticated=>1,admin_preview=>1,linux_choice=>$position eq '1' ? 1 : 0,previous_page=>$previous,next_page=>$next};
    };
    return 1;
}
1;
