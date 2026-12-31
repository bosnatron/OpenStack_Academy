package Academy::Administrator;
use strict;
use warnings;
use Carp qw(croak);
use Academy::SessionGuard;
use Academy::Governance;
use Academy::TeachingMaterials;
use Academy::CourseSetup;
use Academy::AdminInventory;
use Academy::Achievements;
use Academy::Storage qw(require_ceo_admin);

# Internal boundary only. No provisioning or administrator registration exists.
sub new {
    my ($class,%args)=@_;
    return bless {dbh=>$args{dbh},ceo_account_id=>$args{ceo_account_id},guard=>Academy::SessionGuard->new(%args),governance=>Academy::Governance->new(dbh=>$args{dbh},ceo_account_id=>$args{ceo_account_id}),materials=>Academy::TeachingMaterials->new(dbh=>$args{dbh}),achievements=>Academy::Achievements->new(%args),course=>Academy::CourseSetup->new(dbh=>$args{dbh}),inventory=>Academy::AdminInventory->new(dbh=>$args{dbh},ceo_account_id=>$args{ceo_account_id})},$class;
}
sub _rubric_run {
    my ($self,$method,$args,@fields)=@_;my %allowed=map {$_=>1} ('session',@fields);
    croak 'invalid request' if grep {!$allowed{$_}} keys %$args;
    return $self->{guard}->perform(session=>$args->{session},role=>'administrator',action=>sub {
        my ($ctx)=@_;return {data=>$self->{achievements}->$method(administrator_id=>$ctx->{account_id},map {$_=>$args->{$_}} @fields),last_seen=>$ctx->{last_seen}};
    });
}
sub create_rubric {my ($s,%a)=@_;$s->_rubric_run('create_rubric',\%a,qw(competency_id instructions_bs instructions_en))}
sub update_rubric {my ($s,%a)=@_;$s->_rubric_run('update_rubric',\%a,qw(rubric_id expected_revision instructions_bs instructions_en))}
sub approve_rubric {my ($s,%a)=@_;$s->_rubric_run('approve_rubric',\%a,qw(rubric_id expected_revision))}
sub withdraw_rubric {my ($s,%a)=@_;$s->_rubric_run('withdraw_rubric',\%a,qw(rubric_id expected_revision))}
sub list_rubrics {my ($s,%a)=@_;$s->_rubric_run('admin_rubrics',\%a)}
sub _run {
    my ($self,$method,$args,@allowed)=@_;
    my %allowed=map {$_=>1} ('session',@allowed);
    croak 'invalid request' if grep {!$allowed{$_}} keys %$args;
    my %fields=%$args;delete $fields{session};
    return $self->{guard}->perform(session=>$args->{session},role=>'administrator',action=>sub {
        my ($ctx)=@_;
        require_ceo_admin($self->{dbh},$ctx->{account_id},$self->{ceo_account_id}) if $method =~ /\Apreview_questions(?:_bilingual)?\z/;
        return {data=>$self->{governance}->$method(%fields,administrator_id=>$ctx->{account_id}),last_seen=>$ctx->{last_seen}};
    });
}
sub set_professor_verification {my ($s,%a)=@_;$s->_run('set_professor_verification',\%a,qw(professor_id expected_status expected_generation status))}
sub set_administrator_role {my ($s,%a)=@_;$s->_run('set_administrator_role',\%a,qw(target_id expected_status expected_generation status))}
sub set_account_active {my ($s,%a)=@_;$s->_run('set_account_active',\%a,qw(target_id expected_active expected_generation active))}
sub set_independent_admission {my ($s,%a)=@_;$s->_run('set_independent_admission',\%a,qw(learner_id expected_revision status))}
sub set_class_active {my ($s,%a)=@_;$s->_run('set_class_active',\%a,qw(class_id expected_active expected_revision active))}
sub update_class {my ($s,%a)=@_;$s->_run('update_class',\%a,qw(class_id expected_revision school city grade academic_year language course capacity))}
sub revoke_class_invitation {my ($s,%a)=@_;$s->_run('revoke_class_invitation',\%a,qw(class_id invitation_id))}
sub preview_questions {my ($s,%a)=@_;$s->_run('preview_questions',\%a,qw(lesson_id language))}
sub preview_questions_bilingual {my ($s,%a)=@_;$s->_run('preview_questions_bilingual',\%a,qw(lesson_id))}
sub create_question {my ($s,%a)=@_;$s->_run('create_question',\%a,qw(lesson_id prompt_bs prompt_en choice1_bs choice1_en choice2_bs choice2_en choice3_bs choice3_en choice4_bs choice4_en correct_choice))}
sub update_question {my ($s,%a)=@_;$s->_run('update_question',\%a,qw(question_id expected_revision prompt_bs prompt_en choice1_bs choice1_en choice2_bs choice2_en choice3_bs choice3_en choice4_bs choice4_en correct_choice))}
sub set_question_approval {my ($s,%a)=@_;$s->_run('set_question_approval',\%a,qw(question_id expected_revision approved))}
sub set_lesson_timing {my ($s,%a)=@_;$s->_run('set_lesson_timing',\%a,qw(lesson_id expected_revision expected_study_wait expected_answer_wait study_wait_seconds answer_wait_seconds))}
sub set_first_assessment {my ($s,%a)=@_;$s->_run('set_first_assessment',\%a,qw(lesson_id expected_enabled expected_revision enabled))}
sub initialize_course {
    my ($self,%args)=@_;
    croak 'invalid request' if grep {$_ ne 'session'} keys %args;
    return $self->{guard}->perform(session=>$args{session},role=>'administrator',action=>sub {
        my ($ctx)=@_;return {data=>$self->{course}->initialize(administrator_id=>$ctx->{account_id}),last_seen=>$ctx->{last_seen}};
    });
}
sub summary {
    my ($self,%args)=@_;
    croak 'invalid request' if grep {$_ ne 'session'} keys %args;
    return $self->{guard}->perform(session=>$args{session},role=>'administrator',action=>sub {
        my ($ctx)=@_; return {data=>$self->{inventory}->summary(administrator_id=>$ctx->{account_id}),last_seen=>$ctx->{last_seen}};
    });
}
sub inventory {
    my ($self,%args)=@_;
    croak 'invalid request' if grep {$_ ne 'session' && $_ ne 'kind' && $_ ne 'after_id'} keys %args;
    my %fields=%args;delete $fields{session};
    return $self->{guard}->perform(session=>$args{session},role=>'administrator',action=>sub {
        my ($ctx)=@_;return {data=>$self->{inventory}->list(%fields,administrator_id=>$ctx->{account_id}),last_seen=>$ctx->{last_seen}};
    });
}
sub _material_run {
    my ($self,$method,$args,@allowed)=@_;
    my %allowed=map {$_=>1} ('session',@allowed);
    croak 'invalid request' if grep {!$allowed{$_}} keys %$args;
    my %fields=%$args;delete $fields{session};
    return $self->{guard}->perform(session=>$args->{session},role=>'administrator',action=>sub {
        my ($ctx)=@_;return {data=>$self->{materials}->$method(%fields,administrator_id=>$ctx->{account_id}),last_seen=>$ctx->{last_seen}};
    });
}
sub create_material {my ($s,%a)=@_;$s->_material_run('create',\%a,qw(lesson_id kind title_bs title_en body_bs body_en))}
sub update_material {my ($s,%a)=@_;$s->_material_run('update',\%a,qw(material_id expected_revision title_bs title_en body_bs body_en))}
sub preview_materials {
    my ($self,%args)=@_;
    my %allowed=map {$_=>1} qw(session lesson_id language);
    croak 'invalid request' if grep {!$allowed{$_}} keys %args;
    return $self->{guard}->perform(session=>$args{session},role=>'administrator',action=>sub {
        my ($ctx)=@_;my $unavailable=0;
        my $rows=$self->{materials}->preview(administrator_id=>$ctx->{account_id},lesson_id=>$args{lesson_id},language=>$args{language},unavailable=>\$unavailable);
        return {data=>$rows,unavailable=>$unavailable?1:0,last_seen=>$ctx->{last_seen}};
    });
}
sub material_detail {my ($s,%a)=@_;$s->_material_run('detail',\%a,qw(material_id))}
sub publish_material {my ($s,%a)=@_;$s->_material_run('set_status',{%a,status=>'published'},qw(material_id expected_revision status))}
sub withdraw_material {my ($s,%a)=@_;$s->_material_run('set_status',{%a,status=>'withdrawn'},qw(material_id expected_revision status))}
1;
