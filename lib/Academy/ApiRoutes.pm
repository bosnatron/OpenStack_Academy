package Academy::ApiRoutes;
use strict;
use warnings;
use Dancer2 appname=>'Web';
use Dancer2::Plugin::DBIC;
use Scalar::Util qw(blessed);
use JSON::PP ();
use Academy::SQLiteCompat ();
use Academy::Portal;
use Academy::DatabaseBinding;
my $active_portal;

# Routes are registered only by an explicitly configured trusted caller.
# The caller must configure Dancer's DBIC session engine and the portal with
# the same database. These routes neither perform authentication nor install
# CSRF middleware, and the production site does not enable them yet.
sub install_from_config {
    my ($class)=@_;
    die 'server-side DBIC sessions required' unless (config->{session} // '') eq 'DBIC';
    my $settings=config->{academy_foundation};
    die 'foundation session limits required' unless ref($settings) eq 'HASH';
    my $connection=config->{engines}{session}{DBIC}{db_connection_name} // '';
    die 'default DBIC session connection required' unless $connection eq 'default';
    my $dbh=schema('default')->storage->dbh;
    my $portal=Academy::Portal->new(dbh=>$dbh,max_age=>$settings->{session_max_age},idle_timeout=>$settings->{session_idle_timeout},font_path=>$settings->{report_font_path},ceo_account_id=>$settings->{ceo_account_id});
    return $class->install(portal=>$portal);
}
sub install {
    my ($class,%args)=@_;
    my $portal=$args{portal};
    die 'portal required' unless blessed($portal) && $portal->isa('Academy::Portal');
    die 'server-side DBIC sessions required' unless (config->{session} // '') eq 'DBIC';
    my $connection=config->{engines}{session}{DBIC}{db_connection_name} // '';
    die 'default DBIC session connection required' unless $connection eq 'default';
    # Calling schema initializes DBICx::Sugar before the session engine uses it.
    # Reject different or in-memory databases so session and authority cannot
    # silently diverge. The portal still controls its own transaction handle.
    my $session_db=schema('default')->storage->dbh;
    Academy::DatabaseBinding->require_same($session_db,$portal->{registry}{dbh});
    $active_portal=$portal;
    my $respond=sub {
        my ($operation,$input)=@_;
        response_header 'Cache-Control'=>'no-store';
        response_header 'X-Content-Type-Options'=>'nosniff';
        content_type 'application/json';
        unless (session('academy_unlocked')) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        my $result=eval {$portal->execute(session->id,$operation,$input)};
        unless ($result) {status 403;return JSON::PP::encode_json({error=>'access unavailable'})}
        response_header 'X-Academy-Materials-Unavailable'=>'1' if $operation eq 'professor.materials' && $result->{unavailable};
        return JSON::PP::encode_json($result->{data});
    };
    get '/academy/api/progress' => sub {$respond->('learner.overview',{})};
    get '/academy/api/progress/export/:format' => sub {
        response_header 'Cache-Control'=>'no-store';response_header 'X-Content-Type-Options'=>'nosniff';
        my $format=route_parameters->get('format');my $language=query_parameters->get('language') // 'bs';
        unless (session('academy_unlocked') && defined($format) && ($format eq 'xml' || $format eq 'pdf') && ($language eq 'bs' || $language eq 'en')) {
            status 403;return 'Export unavailable';
        }
        my $result=eval {$portal->execute(session->id,'learner.export_progress',{format=>$format,language=>$language})};
        unless ($result) {status 403;return 'Export unavailable'}
        content_type($format eq 'xml' ? 'application/xml; charset=UTF-8' : 'application/pdf');
        response_header 'Content-Disposition'=>"attachment; filename=\"academy-progress.$format\"";
        return $result->{data};
    };
    get '/academy/api/achievements' => sub {$respond->('learner.achievement_overview',{})};
    get '/academy/api/classes/:class_id/practicals' => sub {
        $respond->('professor.practical_submissions',{class_id=>route_parameters->get('class_id')});
    };
    get '/academy/assessment/:lesson_id' => sub {
        response_header 'Cache-Control'=>'no-store';
        my $id=route_parameters->get('lesson_id');my $class=query_parameters->get('class_id');
        unless (session('academy_unlocked') && defined($id) && $id =~ /\A[1-9][0-9]{0,17}\z/
          && (!defined($class) || $class =~ /\A[1-9][0-9]{0,17}\z/)) {
            status 403;return 'Assessment unavailable';
        }
        my $overview=eval {$portal->execute(session->id,'learner.overview',{})};
        unless ($overview && grep {$_->{id} == $id && $_->{unlocked} && $_->{student_available} && $_->{assessment_enabled}} @{$overview->{data}{lessons}}) {
            status 403;return 'Assessment unavailable';
        }
        return template 'AcademyAssessment',{authenticated=>1,unlocked=>1,lesson_id=>$id,class_id=>$class,previous_page=>'/Step01'};
    };
    get '/academy/achievements' => sub {
        response_header 'Cache-Control'=>'no-store';
        my $overview=session('academy_unlocked') ? eval {$portal->execute(session->id,'learner.overview',{})} : undef;
        unless ($overview && ($overview->{data}{admission} // '') ne 'pending') {status 403;return 'Achievements unavailable'}
        return template 'AcademyAchievements',{authenticated=>1,unlocked=>1,previous_page=>'/'};
    };
    get '/academy/practice' => sub {
        response_header 'Cache-Control'=>'no-store';
        my $overview=session('academy_unlocked') ? eval {$portal->execute(session->id,'learner.overview',{})} : undef;
        unless ($overview && grep {$_->{position}==1 && $_->{unlocked} && $_->{student_available}} @{$overview->{data}{lessons}}) {
            status 403;return 'Practice unavailable';
        }
        return template 'AcademyPractice',{authenticated=>1,unlocked=>1,previous_page=>'/Step01'};
    };
    get '/academy/api/classes' => sub {
        return $respond->('professor.list_classes',{});
    };
    get '/academy/api/professor/lessons' => sub {
        return $respond->('professor.lessons',{});
    };
    get '/academy/api/materials/:lesson_id' => sub {
        return $respond->('professor.materials',{lesson_id=>route_parameters->get('lesson_id'),language=>query_parameters->get('language') // 'bs'});
    };
    # Every mutation uses the installed PSGI CSRF wrapper and a server-side
    # session. The route chooses the operation; callers cannot supply an actor.
    my $mutate=sub {
        my ($operation,$fields)=@_;
        unless (request->env->{'academy.csrf_checked'}) {
            response_header 'Cache-Control'=>'no-store';content_type 'application/json';
            status 403;return JSON::PP::encode_json({error=>'access unavailable'});
        }
        my $input=eval {+{map {$_=>Academy::SQLiteCompat::decode_form_value(body_parameters->get($_))} @$fields}};
        unless ($input) {
            response_header 'Cache-Control'=>'no-store';content_type 'application/json';
            status 403;return JSON::PP::encode_json({error=>'access unavailable'});
        }
        return $respond->($operation,$input);
    };
    post '/academy/api/professor/request' => sub {$mutate->('learner.request_professor',[])};
    post '/academy/api/achievements/reconcile' => sub {$mutate->('learner.reconcile_achievements',[])};
    post '/academy/api/achievements/submit' => sub {$mutate->('learner.submit_practical',[qw(competency_id class_id submitted_work)])};
    post '/academy/api/professor/practicals/review' => sub {$mutate->('professor.review_practical',[qw(submission_id expected_revision decision)])};
    post '/academy/api/classes/create' => sub {
        $mutate->('professor.create_class',[qw(school city grade academic_year language course capacity)]);
    };
    post '/academy/api/classes/update' => sub {
        $mutate->('professor.update_class',[qw(class_id expected_revision school city grade academic_year language course capacity)]);
    };
    post '/academy/api/classes/archive' => sub {$mutate->('professor.archive_class',[qw(class_id expected_revision)])};
    post '/academy/api/classes/invitations/issue' => sub {$mutate->('professor.issue_invitation',[qw(class_id expires_at)])};
    post '/academy/api/classes/invitations/revoke' => sub {$mutate->('professor.revoke_invitation',[qw(class_id invitation_id)])};
    post '/academy/api/classes/members/remove' => sub {$mutate->('professor.remove_member',[qw(class_id learner_id)])};
    post '/academy/api/classes/join' => sub {$mutate->('learner.redeem_invitation',[qw(token)])};
    post '/academy/api/study/begin' => sub {$mutate->('learner.begin_study',[qw(lesson_id)])};
    post '/academy/api/study/time/start' => sub {$mutate->('learner.start_study_time',[qw(lesson_id)])};
    post '/academy/api/study/time/change' => sub {$mutate->('learner.change_study_time',[qw(lesson_id revision action)])};
    post '/academy/api/study/time/activity' => sub {$mutate->('learner.study_activity',[qw(lesson_id tab_token sequence action event_at)])};
    post '/academy/api/assessment/start' => sub {$mutate->('learner.start_attempt',[qw(lesson_id class_id)])};
    # Presentation records the initial display time, so it is a protected
    # mutation even though it also returns the learner-facing questions.
    post '/academy/api/assessment/present' => sub {$mutate->('learner.read_attempt',[qw(attempt_id language)])};
    post '/academy/api/assessment/answer' => sub {$mutate->('learner.answer',[qw(attempt_id sequence choice)])};
    post '/academy/api/assessment/grade' => sub {$mutate->('learner.grade',[qw(attempt_id)])};
    post '/academy/api/practice/terminal' => sub {$mutate->('learner.practice_terminal',[qw(input language)])};
    get '/academy/api/classes/:class_id/invitations' => sub {
        return $respond->('professor.list_invitations',{class_id=>route_parameters->get('class_id')});
    };
    get '/academy/api/classes/:class_id/report' => sub {
        return $respond->('professor.class_report',{class_id=>route_parameters->get('class_id')});
    };
    get '/academy/api/classes/:class_id/export/:format' => sub {
        response_header 'Cache-Control'=>'no-store';response_header 'X-Content-Type-Options'=>'nosniff';
        my $id=route_parameters->get('class_id');my $format=route_parameters->get('format');
        my $language=query_parameters->get('language') // 'bs';
        unless (session('academy_unlocked') && defined($id) && $id =~ /\A[1-9][0-9]{0,17}\z/
          && defined($format) && ($format eq 'csv' || $format eq 'pdf' || $format eq 'xml') && ($language eq 'bs' || $language eq 'en')) {
            status 403;return 'Export unavailable';
        }
        my $result=eval {$portal->execute(session->id,'professor.export_report',{class_id=>$id,format=>$format,language=>$language})};
        unless ($result) {status 403;return 'Export unavailable'}
        content_type($format eq 'csv' ? 'text/csv; charset=UTF-8' : $format eq 'xml' ? 'application/xml; charset=UTF-8' : 'application/pdf');
        response_header 'Content-Disposition'=>"attachment; filename=\"class-$id.$format\"";
        return $result->{data};
    };
    return 1;
}
sub learner_authorized {
    my ($class,$session_id)=@_;
    return 0 unless $active_portal;
    return eval {$active_portal->learner_authorized($session_id)} ? 1 : 0;
}
sub learner_signed_in {
    my ($class,$session_id)=@_;
    return 0 unless $active_portal;
    return eval {$active_portal->learner_signed_in($session_id)} ? 1 : 0;
}
sub learner_overview {
    my ($class,$session_id)=@_;
    die 'portal unavailable' unless $active_portal;
    return $active_portal->execute($session_id,'learner.overview',{});
}
sub administrator_authorized {
    my ($class,$session_id)=@_;
    return 0 unless $active_portal;
    return eval {$active_portal->administrator_authorized($session_id)} ? 1 : 0;
}
sub administrator_ceo_authorized {
    my ($class,$session_id)=@_;
    return 0 unless $active_portal;
    return eval {$active_portal->administrator_ceo_authorized($session_id)} ? 1 : 0;
}
sub administrator_preview_questions {
    my ($class,$session_id,$lesson_id,$language)=@_;
    die 'portal unavailable' unless $active_portal;
    return $active_portal->execute($session_id,'administrator.preview_questions',{lesson_id=>$lesson_id,language=>$language});
}
sub administrator_preview_bilingual {
    my ($class,$session_id,$lesson_id)=@_;
    die 'portal unavailable' unless $active_portal;
    return $active_portal->execute($session_id,'administrator.preview_questions_bilingual',{lesson_id=>$lesson_id});
}
sub administrator_inventory {
    my ($class,$session_id,$kind,$after_id)=@_;
    die 'portal unavailable' unless $active_portal;
    return $active_portal->execute($session_id,'administrator.inventory',{kind=>$kind,after_id=>$after_id});
}
sub administrator_summary {
    my ($class,$session_id)=@_;
    die 'portal unavailable' unless $active_portal;
    return $active_portal->execute($session_id,'administrator.summary',{});
}
sub administrator_material_detail {
    my ($class,$session_id,$material_id)=@_;
    die 'portal unavailable' unless $active_portal;
    return $active_portal->execute($session_id,'administrator.material_detail',{material_id=>$material_id});
}
sub administrator_operation {
    my ($class,$session_id,$operation,$input)=@_;
    die 'portal unavailable' unless $active_portal;
    my %allowed=map {$_=>1} qw(initialize_course set_professor_verification set_administrator_role set_account_active set_independent_admission set_class_active update_class revoke_class_invitation create_question update_question set_question_approval set_lesson_timing set_first_assessment create_material update_material publish_material withdraw_material create_rubric update_rubric approve_rubric withdraw_rubric list_rubrics);
    die 'operation unavailable' unless defined($operation) && !ref($operation) && $allowed{$operation};
    return $active_portal->execute($session_id,"administrator.$operation",$input);
}
sub professor_authorized {
    my ($class,$session_id)=@_;
    return 0 unless $active_portal;
    return eval {$active_portal->execute($session_id,'professor.list_classes',{});1} ? 1 : 0;
}
1;
