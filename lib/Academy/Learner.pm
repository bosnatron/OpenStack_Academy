package Academy::Learner;
use strict;
use warnings;
use Carp qw(croak);
use Academy::SessionGuard;
use Academy::Assessment;
use Academy::StudyTime;
use Academy::School;
use Academy::VirtualTerminal;
use Academy::Achievements;
use Academy::ProgressReport;
use Academy::Storage qw(learner_admitted require_learner_admitted);

# Internal facade. The caller must load the session from the server-side
# Dancer session engine and persist returned last_seen after success. No HTTP
# routes are installed here. All services must share the same SQLite handle.
sub new {
    my ($class,%args)=@_;
    my $guard=Academy::SessionGuard->new(%args);
    my $assessment=Academy::Assessment->new(dbh=>$args{dbh});
    return bless {guard=>$guard,assessment=>$assessment,achievements=>Academy::Achievements->new(%args),study_time=>Academy::StudyTime->new(dbh=>$args{dbh}),progress_report=>Academy::ProgressReport->new(%args),school=>Academy::School->new(dbh=>$args{dbh}),dbh=>$args{dbh}},$class;
}
sub _only {
    my ($args,@allowed)=@_;
    my %allowed=map {$_=>1} ('session',@allowed);
    croak 'invalid request' if grep {!$allowed{$_}} keys %$args;
}
sub _run {
    my ($self,$args,$action)=@_;
    return $self->{guard}->perform(session=>$args->{session},role=>'learner',action=>sub {
        my ($ctx)=@_;
        return {data=>$action->($ctx->{account_id}),last_seen=>$ctx->{last_seen}};
    });
}
sub begin_study {
    my ($self,%args)=@_;_only(\%args,'lesson_id');
    return $self->_run(\%args,sub {return $self->{assessment}->begin_study(learner_id=>$_[0],lesson_id=>$args{lesson_id})});
}
sub start_study_time {
    my ($self,%args)=@_;_only(\%args,'lesson_id');
    return $self->_run(\%args,sub {return $self->{study_time}->start(learner_id=>$_[0],lesson_id=>$args{lesson_id})});
}
sub change_study_time {
    my ($self,%args)=@_;_only(\%args,'lesson_id','revision','action');
    return $self->_run(\%args,sub {return $self->{study_time}->change(learner_id=>$_[0],lesson_id=>$args{lesson_id},revision=>$args{revision},action=>$args{action})});
}
sub study_activity {
    my ($self,%args)=@_;_only(\%args,qw(lesson_id tab_token sequence action event_at));
    croak 'activity unavailable' if ($args{action}//'') ne 'open' && !defined($args{event_at});
    return $self->_run(\%args,sub {return $self->{study_time}->activity(learner_id=>$_[0],map {$_=>$args{$_}} qw(lesson_id tab_token sequence action event_at))});
}
sub overview {
    my ($self,%args)=@_;_only(\%args);
    return $self->_run(\%args,sub {
        my ($learner)=@_; my $dbh=$self->{dbh};
        unless (learner_admitted($dbh,$learner)) {
            my ($status)=$dbh->selectrow_array('SELECT status FROM academy_professor_verifications WHERE professor_id=?',undef,$learner);
            return {lessons=>[],attempts=>[],classes=>[],admission=>'pending',professor_status=>$status // 'none'};
        }
        my $lessons=$dbh->selectall_arrayref(q{SELECT l.id,l.position,l.student_available,l.assessment_enabled,
          COALESCE(p.unlocked,CASE WHEN l.position=1 AND l.student_available=1 THEN 1 ELSE 0 END) AS unlocked FROM academy_lessons l
          LEFT JOIN academy_progress p ON p.lesson_id=l.id AND p.learner_id=? ORDER BY l.position}, {Slice=>{}}, $learner);
        my $attempts=$dbh->selectall_arrayref(q{SELECT id,lesson_id,class_id,state,invalidated,score,result,started_at,graded_at
          FROM assessment_attempts WHERE learner_id=? ORDER BY id}, {Slice=>{}}, $learner);
        my $classes=$dbh->selectall_arrayref(q{SELECT c.id,c.school,c.city,c.grade,c.academic_year,c.language,c.course
          FROM academy_classes c JOIN academy_class_members m ON m.class_id=c.id
          JOIN academy_accounts a ON a.id=c.professor_id AND a.active=1 AND a.identity_verified=1
          JOIN academy_account_roles r ON r.account_id=a.id AND r.role='professor' AND r.status='active'
          JOIN academy_professor_verifications v ON v.professor_id=a.id AND v.status='verified'
          WHERE m.learner_id=? AND c.active=1 AND EXISTS(SELECT 1 FROM academy_invitations i WHERE i.class_id=c.id AND i.used_by=m.learner_id AND i.state='used') ORDER BY c.id}, {Slice=>{}}, $learner);
        my ($professor_status)=$dbh->selectrow_array(
          'SELECT status FROM academy_professor_verifications WHERE professor_id=?',undef,$learner);
        my ($independent)=$dbh->selectrow_array(q{SELECT 1 FROM academy_independent_admission WHERE learner_id=? AND status='approved'},undef,$learner);
        # An unrelated class grant must not expose independent or other-class
        # attempts. The class list was independently validated above in this
        # same transaction, so filter snapshots against their recorded scope.
        my %allowed_class=map {$_->{id}=>1} @$classes;
        $attempts=[grep {defined($_->{class_id}) ? $allowed_class{$_->{class_id}} : $independent} @$attempts];
        my $approved_practicals=$dbh->selectcol_arrayref(q{SELECT class_id FROM academy_practical_submissions
          WHERE learner_id=? AND status='approved' AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL},undef,$learner);
        my $report_available=(grep {$_->{state} eq 'graded' && !$_->{invalidated}} @$attempts)
          || (grep {$allowed_class{$_}} @$approved_practicals);
        return {lessons=>$lessons,attempts=>$attempts,classes=>$classes,independent_approved=>$independent ? 1 : 0,
          progress_report_available=>$report_available ? 1 : 0,professor_status=>defined($professor_status) ? $professor_status : 'none'};
    });
}
sub export_progress {
    my ($self,%args)=@_;_only(\%args,'format','language');
    return $self->_run(\%args,sub {
        my $report=$self->{progress_report}->collect($_[0]);
        return $self->{progress_report}->render(report=>$report,format=>$args{format},language=>$args{language});
    });
}
sub start_attempt {
    my ($self,%args)=@_;_only(\%args,'lesson_id','class_id');
    return $self->_run(\%args,sub {return $self->{assessment}->start_attempt(learner_id=>$_[0],lesson_id=>$args{lesson_id},class_id=>$args{class_id})});
}
sub read_attempt {
    my ($self,%args)=@_;_only(\%args,'attempt_id','language');
    return $self->_run(\%args,sub {return $self->{assessment}->read_attempt(learner_id=>$_[0],attempt_id=>$args{attempt_id},language=>$args{language})});
}
sub answer {
    my ($self,%args)=@_;_only(\%args,'attempt_id','sequence','choice');
    return $self->_run(\%args,sub {return $self->{assessment}->answer(learner_id=>$_[0],attempt_id=>$args{attempt_id},sequence=>$args{sequence},choice=>$args{choice})});
}
sub grade {
    my ($self,%args)=@_;_only(\%args,'attempt_id');
    return $self->_run(\%args,sub {return $self->{assessment}->grade(learner_id=>$_[0],attempt_id=>$args{attempt_id})});
}
sub achievement_overview {
    my ($self,%args)=@_;_only(\%args);
    return $self->_run(\%args,sub {return $self->{achievements}->overview(learner_id=>$_[0])});
}
sub reconcile_achievements {
    my ($self,%args)=@_;_only(\%args);
    return $self->_run(\%args,sub {return $self->{achievements}->reconcile(learner_id=>$_[0])});
}
sub submit_practical {
    my ($self,%args)=@_;_only(\%args,qw(competency_id class_id submitted_work));
    return $self->_run(\%args,sub {return $self->{achievements}->submit(learner_id=>$_[0],map {$_=>$args{$_}} qw(competency_id class_id submitted_work))});
}
sub redeem_invitation {
    my ($self,%args)=@_;_only(\%args,'token');
    return $self->_run(\%args,sub {return $self->{school}->redeem_invitation(learner_id=>$_[0],token=>$args{token})});
}
sub request_professor {
    my ($self,%args)=@_;_only(\%args);
    return $self->_run(\%args,sub {return $self->{school}->request_professor(learner_id=>$_[0])});
}
sub practice_terminal {
    my ($self,%args)=@_;_only(\%args,'input','language');
    return $self->_run(\%args,sub {
        my ($learner)=@_;
        require_learner_admitted($self->{dbh},$learner);
        my ($allowed)=$self->{dbh}->selectrow_array(q{SELECT 1 FROM academy_lessons l
          LEFT JOIN academy_progress p ON p.lesson_id=l.id AND p.learner_id=?
          WHERE l.position=1 AND l.student_available=1 AND COALESCE(p.unlocked,1)=1},undef,$learner);
        croak 'practice unavailable' unless $allowed;
        return Academy::VirtualTerminal->run(input=>$args{input},language=>$args{language});
    });
}
1;
