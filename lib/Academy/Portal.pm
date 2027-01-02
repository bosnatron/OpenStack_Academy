package Academy::Portal;
use strict;
use warnings;
use Carp qw(croak);
use Academy::SessionRegistry;
use Academy::Learner;
use Academy::Professor;
use Academy::Administrator;
use Academy::Storage qw(learner_admitted require_ceo_admin);

# Internal integration boundary. The first argument to execute must be read
# from the server-side Dancer session engine, never from HTTP input. Request
# payloads may not provide sessions or actor identities. This module does not
# create a route, authenticate users, or implement CSRF protection.
my %operations=(
    'learner.overview' => ['learner','overview'],
    'learner.export_progress' => ['learner','export_progress'],
    'learner.begin_study' => ['learner','begin_study'],
    'learner.start_study_time' => ['learner','start_study_time'],
    'learner.change_study_time' => ['learner','change_study_time'],
    'learner.study_activity' => ['learner','study_activity'],
    'learner.start_attempt' => ['learner','start_attempt'],
    'learner.read_attempt' => ['learner','read_attempt'],
    'learner.answer' => ['learner','answer'],
    'learner.grade' => ['learner','grade'],
    'learner.achievement_overview' => ['learner','achievement_overview'],
    'learner.reconcile_achievements' => ['learner','reconcile_achievements'],
    'learner.submit_practical' => ['learner','submit_practical'],
    'learner.redeem_invitation' => ['learner','redeem_invitation'],
    'learner.request_professor' => ['learner','request_professor'],
    'learner.practice_terminal' => ['learner','practice_terminal'],
    'professor.create_class' => ['professor','create_class'],
    'professor.list_classes' => ['professor','list_classes'],
    'professor.update_class' => ['professor','update_class'],
    'professor.issue_invitation' => ['professor','issue_invitation'],
    'professor.list_invitations' => ['professor','list_invitations'],
    'professor.revoke_invitation' => ['professor','revoke_invitation'],
    'professor.remove_member' => ['professor','remove_member'],
    'professor.archive_class' => ['professor','archive_class'],
    'professor.class_report' => ['professor','class_report'],
    'professor.materials' => ['professor','materials'],
    'professor.lessons' => ['professor','lessons'],
    'professor.practical_submissions' => ['professor','practical_submissions'],
    'professor.review_practical' => ['professor','review_practical'],
    'professor.export_report' => ['professor','export_report'],
    'administrator.set_professor_verification' => ['administrator','set_professor_verification'],
    'administrator.set_administrator_role' => ['administrator','set_administrator_role'],
    'administrator.set_account_active' => ['administrator','set_account_active'],
    'administrator.set_independent_admission' => ['administrator','set_independent_admission'],
    'administrator.set_class_active' => ['administrator','set_class_active'],
    'administrator.update_class' => ['administrator','update_class'],
    'administrator.revoke_class_invitation' => ['administrator','revoke_class_invitation'],
    'administrator.preview_questions' => ['administrator','preview_questions'],
    'administrator.preview_questions_bilingual' => ['administrator','preview_questions_bilingual'],
    'administrator.create_question' => ['administrator','create_question'],
    'administrator.update_question' => ['administrator','update_question'],
    'administrator.set_question_approval' => ['administrator','set_question_approval'],
    'administrator.set_lesson_timing' => ['administrator','set_lesson_timing'],
    'administrator.set_first_assessment' => ['administrator','set_first_assessment'],
    'administrator.initialize_course' => ['administrator','initialize_course'],
    'administrator.inventory' => ['administrator','inventory'],
    'administrator.summary' => ['administrator','summary'],
    'administrator.create_material' => ['administrator','create_material'],
    'administrator.update_material' => ['administrator','update_material'],
    'administrator.preview_materials' => ['administrator','preview_materials'],
    'administrator.material_detail' => ['administrator','material_detail'],
    'administrator.publish_material' => ['administrator','publish_material'],
    'administrator.withdraw_material' => ['administrator','withdraw_material'],
    'administrator.create_rubric' => ['administrator','create_rubric'],
    'administrator.update_rubric' => ['administrator','update_rubric'],
    'administrator.approve_rubric' => ['administrator','approve_rubric'],
    'administrator.withdraw_rubric' => ['administrator','withdraw_rubric'],
    'administrator.list_rubrics' => ['administrator','list_rubrics'],
);
sub new {
    my ($class,%args)=@_;
    my $ceo=$args{ceo_account_id};
    croak 'invalid CEO account binding' if defined($ceo) && (ref($ceo) || $ceo !~ /\A[1-9][0-9]{0,17}\z/);
    return bless {
        ceo_account_id=>$ceo,
        registry=>Academy::SessionRegistry->new(%args),
        learner=>Academy::Learner->new(%args),
        professor=>Academy::Professor->new(%args),
        administrator=>Academy::Administrator->new(%args),
    },$class;
}
sub execute {
    my ($self,$session_id,$operation,$input)=@_;
    croak 'invalid request' unless defined($operation) && !ref($operation) && exists $operations{$operation};
    croak 'invalid request' unless ref($input) eq 'HASH';
    croak 'invalid request' if exists($input->{session}) || exists($input->{session_id});
    my ($role,$method)=@{$operations{$operation}};
    return $self->{registry}->perform(session_id=>$session_id,role=>$role,action=>sub {
        my ($session)=@_;
        if ($operation =~ /\Aadministrator\.preview_questions(?:_bilingual)?\z/) {
            require_ceo_admin($self->{registry}{dbh},$session->{account_id},$self->{ceo_account_id});
        }
        return $self->{$role}->$method(%$input,session=>$session);
    });
}
sub learner_authorized {
    my ($self,$session_id)=@_;
    return $self->{registry}->perform(session_id=>$session_id,role=>'learner',action=>sub {learner_admitted($self->{registry}{dbh},$_[0]{account_id})});
}
sub learner_signed_in {
    my ($self,$session_id)=@_;
    return $self->{registry}->perform(session_id=>$session_id,role=>'learner',action=>sub {1});
}
sub administrator_authorized {
    my ($self,$session_id)=@_;
    return $self->{registry}->perform(session_id=>$session_id,role=>'administrator',action=>sub {1});
}
sub administrator_ceo_authorized {
    my ($self,$session_id)=@_;
    return 0 unless defined $self->{ceo_account_id};
    return $self->{registry}->perform(session_id=>$session_id,role=>'administrator',action=>sub {require_ceo_admin($self->{registry}{dbh},$_[0]{account_id},$self->{ceo_account_id})});
}
1;
