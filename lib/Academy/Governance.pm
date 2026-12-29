package Academy::Governance;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_active_role);
use Academy::School ();
use Academy::QuestionAccess qw(require_question_write);
use JSON::PP ();

sub new {
    my ($class,%args)=@_;
    my $self=$class->SUPER::new(%args);
    $self->{ceo_account_id}=$args{ceo_account_id};
    return $self;
}

# Internal service; caller obtains administrator_id from a verified session.
# No administrator account or self-registration path is created here.
sub update_class {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $class=valid_id($args{class_id});my $revision=valid_id($args{expected_revision});
    my ($fields,$capacity)=Academy::School::_validated_class_values(\%args);
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $current=$dbh->selectrow_hashref(q{SELECT id,school,city,grade,academic_year,language,course,capacity,revision FROM academy_classes WHERE id=? AND active=1},undef,$class);
        croak 'class unavailable' unless $current;
        my $changed=Academy::School::_update_class_values($dbh,$class,$current,$revision,$fields,$capacity);
        if ($changed) {
            my $after=$dbh->selectrow_hashref(q{SELECT school,city,grade,academic_year,language,course,capacity,revision FROM academy_classes WHERE id=?},undef,$class);
            my @keys=qw(school city grade academic_year language course capacity);
            my %before=map {$_=>$current->{$_}} @keys;
            my %new=map {$_=>$after->{$_}} @keys;
            my $json=JSON::PP->new->canonical;
            $dbh->do('INSERT INTO academy_admin_class_edit_audit(actor_id,class_id,old_revision,new_revision,old_values,new_values) VALUES(?,?,?,?,?,?)',undef,
              $admin,$class,$revision,$after->{revision},$json->encode(\%before),$json->encode(\%new));
        }
        return 1;
    });
}
sub set_class_active {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $class=valid_id($args{class_id});my $revision=valid_id($args{expected_revision});
    for my $key (qw(expected_active active)) {
        croak 'invalid class status' unless defined($args{$key}) && !ref($args{$key}) && $args{$key} =~ /\A[01]\z/;
    }
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my ($current,$current_revision)=$dbh->selectrow_array('SELECT active,revision FROM academy_classes WHERE id=?',undef,$class);
        croak 'class unavailable or changed' unless defined($current) && $current==$args{expected_active} && $current_revision==$revision;
        return 1 if $current==$args{active};
        my $revoked=$dbh->do(q{UPDATE academy_invitations SET state='revoked' WHERE class_id=? AND state='open'},undef,$class);
        $dbh->do('UPDATE academy_classes SET active=? WHERE id=?',undef,$args{active},$class);
        $dbh->do('INSERT INTO academy_admin_school_audit(actor_id,class_id,action,revoked_invitations) VALUES(?,?,?,?)',undef,
          $admin,$class,$args{active}?'class_restore':'class_archive',0+$revoked);
        return 1;
    });
}
sub revoke_class_invitation {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $class=valid_id($args{class_id});my $invitation=valid_id($args{invitation_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $changed=$dbh->do(q{UPDATE academy_invitations SET state='revoked' WHERE id=? AND class_id=? AND state='open'},undef,$invitation,$class);
        croak 'invitation unavailable or changed' unless $changed==1;
        $dbh->do(q{INSERT INTO academy_admin_school_audit(actor_id,class_id,invitation_id,action,revoked_invitations) VALUES(?,?,?,'invitation_revoke',1)},undef,$admin,$class,$invitation);
        return 1;
    });
}
sub set_account_active {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $target=valid_id($args{target_id});
    for my $key (qw(expected_active active)) {
        croak 'invalid account status' unless defined($args{$key}) && !ref($args{$key}) && $args{$key} =~ /\A[01]\z/;
    }
    my $generation=$args{expected_generation};
    croak 'invalid expected generation' unless defined($generation) && !ref($generation) && $generation =~ /\A(?:0|[1-9][0-9]{0,17})\z/;
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $account=$dbh->selectrow_hashref('SELECT active,identity_verified,auth_generation FROM academy_accounts WHERE id=?',undef,$target);
        croak 'account unavailable' unless $account;
        croak 'account changed' unless $account->{active} == $args{expected_active} && $account->{auth_generation} == $generation;
        return 1 if $account->{active} == $args{active};
        if (!$args{active} && $account->{identity_verified}) {
            my ($target_admin)=$dbh->selectrow_array(q{SELECT 1 FROM academy_account_roles WHERE account_id=? AND role='administrator' AND status='active'},undef,$target);
            if ($target_admin) {
                my ($count)=$dbh->selectrow_array(q{SELECT COUNT(*) FROM academy_account_roles r JOIN academy_accounts a ON a.id=r.account_id
                  WHERE r.role='administrator' AND r.status='active' AND a.active=1 AND a.identity_verified=1});
                croak 'cannot disable last administrator' if $count<=1;
            }
        }
        $dbh->do('UPDATE academy_accounts SET active=? WHERE id=?',undef,$args{active},$target);
        $dbh->do('INSERT INTO academy_admin_audit(actor_id,action,target_id) VALUES(?,?,?)',undef,$admin,$args{active}?'account_enable':'account_disable',$target);
        return 1;
    });
}
sub set_lesson_timing {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $lesson=valid_id($args{lesson_id});my $revision=valid_id($args{expected_revision});
    my @keys=qw(expected_study_wait expected_answer_wait study_wait_seconds answer_wait_seconds);
    for my $key (@keys) {
        my $value=$args{$key};
        croak 'invalid timing' unless defined($value) && !ref($value) && $value =~ /\A(?:0|[1-9][0-9]{0,14})\z/;
    }
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $row=$dbh->selectrow_hashref('SELECT study_wait_seconds,answer_wait_seconds,timing_revision FROM academy_lessons WHERE id=?',undef,$lesson);
        croak 'lesson unavailable' unless $row;
        croak 'timing changed' unless $row->{timing_revision} == $revision && $row->{study_wait_seconds} == $args{expected_study_wait} && $row->{answer_wait_seconds} == $args{expected_answer_wait};
        return 1 if $row->{study_wait_seconds} == $args{study_wait_seconds} && $row->{answer_wait_seconds} == $args{answer_wait_seconds};
        $dbh->do('UPDATE academy_lessons SET study_wait_seconds=?,answer_wait_seconds=? WHERE id=?',undef,$args{study_wait_seconds},$args{answer_wait_seconds},$lesson);
        $dbh->do('INSERT INTO academy_lesson_timing_audit(actor_id,lesson_id,old_study_wait,new_study_wait,old_answer_wait,new_answer_wait) VALUES(?,?,?,?,?,?)',undef,
          $admin,$lesson,$row->{study_wait_seconds},$args{study_wait_seconds},$row->{answer_wait_seconds},$args{answer_wait_seconds});
        return 1;
    });
}
sub set_first_assessment {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $lesson=valid_id($args{lesson_id});my $revision=valid_id($args{expected_revision});
    for my $key (qw(expected_enabled enabled)) {
        croak 'invalid assessment state' unless defined($args{$key}) && !ref($args{$key}) && $args{$key} =~ /\A[01]\z/;
    }
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $row=$dbh->selectrow_hashref('SELECT position,student_available,assessment_enabled,assessment_revision FROM academy_lessons WHERE id=?',undef,$lesson);
        croak 'assessment unavailable' unless $row && $row->{position}==1;
        croak 'assessment changed' unless $row->{assessment_enabled}==$args{expected_enabled} && $row->{assessment_revision}==$revision;
        return 1 if $row->{assessment_enabled}==$args{enabled};
        if ($args{enabled}) {
            my ($count)=$dbh->selectrow_array('SELECT COUNT(*) FROM assessment_questions WHERE lesson_id=? AND approved=1',undef,$lesson);
            croak 'assessment incomplete' unless $row->{student_available} && $count==10;
        }
        $dbh->do('UPDATE academy_lessons SET assessment_enabled=? WHERE id=?',undef,$args{enabled},$lesson);
        $dbh->do(q{INSERT INTO academy_assessment_state_audit(actor_id,lesson_id,old_enabled,new_enabled,reason) VALUES(?,?,?,?,'administrator')},undef,$admin,$lesson,$row->{assessment_enabled},$args{enabled});
        return 1;
    });
}
sub set_professor_verification {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});
    my $professor=valid_id($args{professor_id});
    my $status=$args{status};
    croak 'invalid verification status' unless defined($status) && !ref($status) && ($status eq 'verified' || $status eq 'revoked');
    my $expected=$args{expected_status};
    croak 'invalid expected status' unless defined($expected) && !ref($expected) && ($expected eq 'pending' || $expected eq 'active');
    my $generation=$args{expected_generation};
    croak 'invalid expected generation' unless defined($generation) && !ref($generation) && $generation =~ /\A(?:0|[1-9][0-9]{0,17})\z/;
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; require_active_role($dbh,$admin,'administrator');
        my ($eligible,$current_generation)=$dbh->selectrow_array(q{SELECT r.status,a.auth_generation FROM academy_accounts a JOIN academy_account_roles r ON r.account_id=a.id
          WHERE a.id=? AND a.active=1 AND a.identity_verified=1 AND r.role='professor' AND r.status IN ('pending','active')},undef,$professor);
        croak 'professor unavailable or changed' unless defined($eligible) && $eligible eq $expected && $current_generation == $generation;
        $dbh->do('UPDATE academy_account_roles SET status=? WHERE account_id=? AND role=?',undef,$status eq 'verified' ? 'active' : 'revoked',$professor,'professor');
        $dbh->do(q{INSERT INTO academy_professor_verifications(professor_id,status,reviewed_by,reviewed_at)
          VALUES(?,?,?,CAST(strftime('%s','now') AS INTEGER))
          ON CONFLICT(professor_id) DO UPDATE SET status=excluded.status,reviewed_by=excluded.reviewed_by,reviewed_at=excluded.reviewed_at},undef,$professor,$status,$admin);
        $dbh->do('UPDATE academy_accounts SET auth_generation=auth_generation+1 WHERE id=?',undef,$professor) if $status eq 'revoked';
        $dbh->do('INSERT INTO academy_admin_audit(actor_id,action,target_id) VALUES(?,?,?)',undef,$admin,"professor_$status",$professor);
        return 1;
    });
}
sub set_administrator_role {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $target=valid_id($args{target_id});
    my $status=$args{status};
    croak 'invalid administrator status' unless defined($status) && !ref($status) && ($status eq 'active' || $status eq 'revoked');
    my $expected=$args{expected_status};
    croak 'invalid expected status' unless defined($expected) && !ref($expected) && $expected =~ /\A(?:none|pending|active|revoked)\z/;
    my $generation=$args{expected_generation};
    croak 'invalid expected generation' unless defined($generation) && !ref($generation) && $generation =~ /\A(?:0|[1-9][0-9]{0,17})\z/;
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $account=$dbh->selectrow_hashref('SELECT active,identity_verified,auth_generation FROM academy_accounts WHERE id=?',undef,$target);
        croak 'account unavailable' unless $account;
        croak 'account unavailable' if $status eq 'active' && (!$account->{active} || !$account->{identity_verified});
        my ($old)=$dbh->selectrow_array(q{SELECT status FROM academy_account_roles WHERE account_id=? AND role='administrator'},undef,$target);
        croak 'administrator status changed' unless ($old // 'none') eq $expected && $account->{auth_generation} == $generation;
        return 1 if defined($old) && $old eq $status;
        croak 'administrator unavailable' if $status eq 'revoked' && (!defined($old) || $old ne 'active');
        if ($status eq 'revoked' && $account->{active} && $account->{identity_verified}) {
            my ($count)=$dbh->selectrow_array(q{SELECT COUNT(*) FROM academy_account_roles r JOIN academy_accounts a ON a.id=r.account_id
              WHERE r.role='administrator' AND r.status='active' AND a.active=1 AND a.identity_verified=1});
            croak 'cannot revoke last administrator' if $count<=1;
        }
        $dbh->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(?,'administrator',?)
          ON CONFLICT(account_id,role) DO UPDATE SET status=excluded.status},undef,$target,$status);
        $dbh->do('UPDATE academy_accounts SET auth_generation=auth_generation+1 WHERE id=?',undef,$target);
        $dbh->do('INSERT INTO academy_admin_audit(actor_id,action,target_id) VALUES(?,?,?)',undef,$admin,"administrator_$status",$target);
        return 1;
    });
}
sub preview_questions {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id}); my $lesson=valid_id($args{lesson_id});
    my $language=$args{language} // 'bs';
    croak 'unsupported language' unless $language eq 'bs' || $language eq 'en';
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; require_active_role($dbh,$admin,'administrator');
        my ($exists)=$dbh->selectrow_array('SELECT 1 FROM academy_lessons WHERE id=?',undef,$lesson);
        croak 'lesson unavailable' unless $exists;
        my $rows=_preview_question_rows($dbh,$lesson);
        return [map {my $r=$_; +{id=>$r->{id},prompt=>$r->{"prompt_$language"},
          (map {("choice$_"=>$r->{"choice${_}_$language"})} 1..4),correct_choice=>$r->{correct_choice},approved=>$r->{approved}}} @$rows];
    });
}
sub _preview_question_rows {
    my ($dbh,$lesson)=@_;
    return $dbh->selectall_arrayref(q{SELECT id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,
      choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved FROM assessment_questions WHERE lesson_id=? ORDER BY id LIMIT 10},{Slice=>{}},$lesson);
}
sub preview_questions_bilingual {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $lesson=valid_id($args{lesson_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        croak 'lesson unavailable' unless $dbh->selectrow_array('SELECT 1 FROM academy_lessons WHERE id=?',undef,$lesson);
        return _preview_question_rows($dbh,$lesson);
    });
}
sub _content {
    my ($value)=@_;
    croak 'invalid question content' unless defined($value) && !ref($value) && length($value)<=4000 && $value =~ /\S/ && $value !~ /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/;
    return $value;
}
sub create_question {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id}); my $lesson=valid_id($args{lesson_id});
    my @fields=qw(prompt_bs prompt_en choice1_bs choice1_en choice2_bs choice2_en choice3_bs choice3_en choice4_bs choice4_en);
    my @values=map {_content($args{$_})} @fields;
    my $correct=$args{correct_choice};
    croak 'invalid correct choice' unless defined($correct) && !ref($correct) && $correct =~ /\A[1-4]\z/;
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; require_active_role($dbh,$admin,'administrator');
        croak 'lesson unavailable' unless $dbh->selectrow_array('SELECT 1 FROM academy_lessons WHERE id=?',undef,$lesson);
        $dbh->do(q{INSERT INTO assessment_questions(lesson_id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice,approved)
          VALUES(?,?,?,?,?,?,?,?,?,?,?,?,0)},undef,$lesson,@values,$correct);
        my $id=$dbh->sqlite_last_insert_rowid;
        $dbh->do(q{INSERT INTO academy_content_audit(actor_id,action,question_id) VALUES(?,'question_create',?)},undef,$admin,$id);
        return $id;
    });
}
sub set_independent_admission {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id}); my $learner=valid_id($args{learner_id});
    my $status=$args{status}; my $revision=$args{expected_revision};
    croak 'invalid admission' unless defined($status) && !ref($status) && $status =~ /\A(?:approved|revoked)\z/
      && defined($revision) && !ref($revision) && $revision =~ /\A(?:0|[1-9][0-9]{0,17})\z/;
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; require_active_role($dbh,$admin,'administrator');
        require_active_role($dbh,$learner,'learner');
        my $old=$dbh->selectrow_hashref('SELECT status,revision FROM academy_independent_admission WHERE learner_id=?',undef,$learner);
        my $old_status=$old ? $old->{status} : 'pending'; my $old_revision=$old ? $old->{revision} : 0;
        croak 'admission changed' unless $revision==$old_revision;
        croak 'admission unchanged' if $old_status eq $status;
        my $next=$old_revision+1;
        if ($old) {
            $dbh->do(q{UPDATE academy_independent_admission SET status=?,revision=?,reviewed_by=?,reviewed_at=CAST(strftime('%s','now') AS INTEGER) WHERE learner_id=? AND revision=?},undef,$status,$next,$admin,$learner,$old_revision);
        } else {
            $dbh->do('INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES(?,?,?,?)',undef,$learner,$status,$next,$admin);
        }
        $dbh->do('INSERT INTO academy_admission_audit(actor_id,learner_id,old_status,new_status,revision) VALUES(?,?,?,?,?)',undef,$admin,$learner,$old_status,$status,$next);
        return 1;
    });
}
sub update_question {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $question=valid_id($args{question_id});my $revision=valid_id($args{expected_revision});
    my @fields=qw(prompt_bs prompt_en choice1_bs choice1_en choice2_bs choice2_en choice3_bs choice3_en choice4_bs choice4_en);
    my @values=map {_content($args{$_})} @fields;
    my $correct=$args{correct_choice};
    croak 'invalid correct choice' unless defined($correct) && !ref($correct) && $correct =~ /\A[1-4]\z/;
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        require_question_write($dbh,$admin,$self->{ceo_account_id},$question);
        my $changed=$dbh->do(q{UPDATE assessment_questions SET prompt_bs=?,prompt_en=?,choice1_bs=?,choice1_en=?,choice2_bs=?,choice2_en=?,
          choice3_bs=?,choice3_en=?,choice4_bs=?,choice4_en=?,correct_choice=?,approved=0,revision=revision+1 WHERE id=? AND revision=?},undef,@values,$correct,$question,$revision);
        croak 'question unavailable or changed' unless $changed==1;
        _invalidate_open_question_attempts($dbh,$question);
        $dbh->do('INSERT INTO academy_question_revision_audit(actor_id,question_id,old_revision,new_revision) VALUES(?,?,?,?)',undef,$admin,$question,$revision,$revision+1);
        _hold_incomplete($dbh,$admin,$question);
        return 1;
    });
}
sub _invalidate_open_question_attempts {
    my ($dbh,$question)=@_;
    $dbh->do(q{UPDATE assessment_attempts SET invalidated=1 WHERE state='open' AND invalidated=0
      AND id IN (SELECT attempt_id FROM assessment_attempt_items WHERE question_id=?)},undef,$question);
}
sub _hold_incomplete {
    my ($dbh,$admin,$question)=@_;
    my $lesson=$dbh->selectrow_hashref(q{SELECT l.id,l.position,l.assessment_enabled FROM academy_lessons l
      JOIN assessment_questions q ON q.lesson_id=l.id WHERE q.id=?},undef,$question);
    if ($lesson && $lesson->{assessment_enabled}) {
        my ($count)=$dbh->selectrow_array('SELECT COUNT(*) FROM assessment_questions WHERE lesson_id=? AND approved=1',undef,$lesson->{id});
        if (($lesson->{position}==1 && $count!=10) || ($lesson->{position}!=1 && $count<100)) {
            $dbh->do('UPDATE academy_lessons SET assessment_enabled=0 WHERE id=?',undef,$lesson->{id});
            $dbh->do(q{INSERT INTO academy_assessment_state_audit(actor_id,lesson_id,old_enabled,new_enabled,reason) VALUES(?,?,1,0,'bank_changed')},undef,$admin,$lesson->{id});
        }
    }
}
sub set_question_approval {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id}); my $question=valid_id($args{question_id});my $revision=valid_id($args{expected_revision});
    my $approved=$args{approved};
    croak 'invalid approval' unless defined($approved) && !ref($approved) && $approved =~ /\A[01]\z/;
    return $self->_transaction(sub {
        my $dbh=$self->{dbh}; require_active_role($dbh,$admin,'administrator');
        require_question_write($dbh,$admin,$self->{ceo_account_id},$question);
        my ($current,$current_revision)=$dbh->selectrow_array('SELECT approved,revision FROM assessment_questions WHERE id=?',undef,$question);
        croak 'question unavailable or changed' unless defined($current) && $current_revision==$revision;
        return 1 if $current == $approved;
        $dbh->do('UPDATE assessment_questions SET approved=?,revision=revision+1 WHERE id=?',undef,$approved,$question);
        _invalidate_open_question_attempts($dbh,$question) unless $approved;
        my $action=$approved ? 'question_approve' : 'question_withdraw';
        $dbh->do('INSERT INTO academy_content_audit(actor_id,action,question_id) VALUES(?,?,?)',undef,$admin,$action,$question);
        _hold_incomplete($dbh,$admin,$question);
        return 1;
    });
}
1;
