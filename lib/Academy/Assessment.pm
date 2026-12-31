package Academy::Assessment;
use strict;
use warnings;
use Carp qw(croak);
use parent "Academy::Storage";
use Academy::Storage qw(valid_id require_active_role require_learner_admitted);

# Construct the companion service while the shared handle is in AutoCommit.
# Portal operations subsequently enter a shared authenticated transaction.
sub new {
    my ($class,%args)=@_;
    my $self=$class->SUPER::new(%args);
    require Academy::Achievements;
    $self->{achievements}=Academy::Achievements->new(dbh=>$args{dbh});
    return $self;
}

# Internal service only: learner_id MUST come from a verified server-side
# identity. This module deliberately registers no HTTP route or login method.
sub _require_class_membership {
    my ($dbh,$learner,$class) = @_;
    unless (defined $class) {
        my ($approved)=$dbh->selectrow_array(q{SELECT 1 FROM academy_independent_admission WHERE learner_id=? AND status='approved'},undef,$learner);
        croak 'independent admission unavailable' unless $approved;
        return 1;
    }
    my ($member)=$dbh->selectrow_array(q{SELECT 1 FROM academy_class_members m
      JOIN academy_classes c ON c.id=m.class_id
      JOIN academy_accounts a ON a.id=c.professor_id
      JOIN academy_account_roles r ON r.account_id=a.id AND r.role='professor' AND r.status='active'
      JOIN academy_professor_verifications v ON v.professor_id=a.id AND v.status='verified'
      WHERE m.class_id=? AND m.learner_id=? AND c.active=1 AND a.active=1 AND a.identity_verified=1
      AND EXISTS(SELECT 1 FROM academy_invitations i WHERE i.class_id=m.class_id AND i.used_by=m.learner_id AND i.state='used')},undef,$class,$learner);
    croak 'class unavailable' unless $member;
}

# Create only the first available lesson's initial record. Existing progress,
# including an explicit lock, is never overwritten. This is called lazily so
# accounts created before the lesson exists can still start when it is ready.
sub ensure_initial_progress {
    my ($self,%args)=@_;
    my $learner=valid_id($args{learner_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_learner_admitted($dbh,$learner);
        $dbh->do(q{INSERT OR IGNORE INTO academy_progress(learner_id,lesson_id,unlocked)
          SELECT ?,id,1 FROM academy_lessons WHERE position=1 AND student_available=1},undef,$learner);
        return 1;
    });
}

sub begin_study {
    my ($self, %args) = @_;
    my $learner = valid_id($args{learner_id});
    my $lesson = valid_id($args{lesson_id});
    return $self->_transaction(sub {
        my $dbh = $self->{dbh};
        require_learner_admitted($dbh, $learner);
        $self->ensure_initial_progress(learner_id=>$learner);
        my ($wait) = $dbh->selectrow_array(q{SELECT l.study_wait_seconds FROM academy_lessons l
            JOIN academy_progress p ON p.lesson_id=l.id WHERE l.id=? AND p.learner_id=?
              AND p.unlocked=1 AND l.student_available=1}, undef, $lesson, $learner);
        croak 'lesson unavailable' unless defined $wait;
        $dbh->do('INSERT INTO academy_study_sessions(learner_id,lesson_id) VALUES(?,?) ON CONFLICT DO NOTHING', undef, $learner, $lesson);
        my ($started) = $dbh->selectrow_array('SELECT started_at FROM academy_study_sessions WHERE learner_id=? AND lesson_id=?', undef, $learner, $lesson);
        return { started_at => $started, available_at => $started + $wait };
    });
}

sub start_attempt {
    my ($self, %args) = @_;
    my $learner = valid_id($args{learner_id});
    my $lesson = valid_id($args{lesson_id});
    my $class = defined($args{class_id}) ? valid_id($args{class_id}) : undef;
    my $dbh = $self->{dbh};
    return $self->_transaction(sub {
        require_learner_admitted($dbh, $learner);
        $self->ensure_initial_progress(learner_id=>$learner);
        unless (defined $class) {
            my ($independent)=$dbh->selectrow_array(q{SELECT 1 FROM academy_independent_admission WHERE learner_id=? AND status='approved'},undef,$learner);
            unless ($independent) {
                my $classes=$dbh->selectcol_arrayref(q{SELECT c.id FROM academy_class_members m JOIN academy_classes c ON c.id=m.class_id AND c.active=1
                  JOIN academy_accounts a ON a.id=c.professor_id AND a.active=1 AND a.identity_verified=1
                  JOIN academy_account_roles r ON r.account_id=a.id AND r.role='professor' AND r.status='active'
                  JOIN academy_professor_verifications v ON v.professor_id=a.id AND v.status='verified'
                  WHERE m.learner_id=? AND EXISTS(SELECT 1 FROM academy_invitations i WHERE i.class_id=m.class_id AND i.used_by=m.learner_id AND i.state='used')},undef,$learner);
                croak 'class selection required' unless @$classes == 1;
                $class=$classes->[0];
            }
        }
        _require_class_membership($dbh,$learner,$class);
        my ($position, $study_wait, $answer_wait) = $dbh->selectrow_array(q{
            SELECT l.position, l.study_wait_seconds, l.answer_wait_seconds FROM academy_lessons l JOIN academy_progress p ON p.lesson_id=l.id
            WHERE l.id=? AND p.learner_id=? AND p.unlocked=1 AND l.assessment_enabled=1 AND l.student_available=1
        }, undef, $lesson, $learner);
        croak 'assessment unavailable' unless defined $position;
        my ($existing) = $dbh->selectrow_array(q{SELECT id FROM assessment_attempts WHERE learner_id=? AND lesson_id=? AND class_id IS ? AND state='open' AND invalidated=0}, undef, $learner, $lesson, $class);
        return $existing if defined $existing;
        if ($study_wait > 0) {
            my ($ready) = $dbh->selectrow_array(q{SELECT 1 FROM academy_study_sessions WHERE learner_id=? AND lesson_id=? AND CAST(strftime('%s','now') AS INTEGER) >= started_at + ?}, undef, $learner, $lesson, $study_wait);
            croak 'study wait incomplete' unless $ready;
        }
        my ($count) = $dbh->selectrow_array('SELECT COUNT(*) FROM assessment_questions WHERE lesson_id=? AND approved=1', undef, $lesson);
        croak 'question bank incomplete' if $count < ($position == 1 ? 10 : 100);
        my $questions = $dbh->selectall_arrayref(q{
            SELECT id,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,
                   choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice
            FROM assessment_questions WHERE lesson_id=? AND approved=1 ORDER BY RANDOM() LIMIT 10
        }, undef, $lesson);
        croak 'question selection incomplete' unless @$questions == 10;
        $dbh->do('INSERT INTO assessment_attempts(learner_id,lesson_id,class_id,answer_wait_seconds) VALUES(?,?,?,?)', undef, $learner, $lesson, $class, $answer_wait);
        my $attempt = $dbh->sqlite_last_insert_rowid;
        my $insert = $dbh->prepare(q{
            INSERT INTO assessment_attempt_items(attempt_id,sequence,question_id,prompt_bs,prompt_en,
              choice1_bs,choice1_en,choice2_bs,choice2_en,choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice)
            VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        });
        my $sequence = 0;
        $insert->execute($attempt, ++$sequence, @$_) for @$questions;
        return $attempt;
    });
}

sub read_attempt {
    my ($self, %args) = @_;
    my $learner = valid_id($args{learner_id});
    my $attempt = valid_id($args{attempt_id});
    my $language = $args{language} // 'bs';
    croak 'unsupported language' unless $language eq 'bs' || $language eq 'en';
    return $self->_transaction(sub {
        my $dbh = $self->{dbh};
        require_learner_admitted($dbh, $learner);
        my $record = $dbh->selectrow_hashref(q{
           SELECT a.id,a.lesson_id,a.class_id,a.state,a.score,a.result
           FROM assessment_attempts a JOIN academy_lessons l ON l.id=a.lesson_id
           JOIN academy_progress p ON p.learner_id=a.learner_id AND p.lesson_id=l.id
           WHERE a.id=? AND a.learner_id=? AND a.invalidated=0 AND p.unlocked=1 AND l.student_available=1 AND l.assessment_enabled=1
        }, undef, $attempt, $learner) or croak 'attempt unavailable';
        _require_class_membership($dbh,$learner,$record->{class_id});
        $dbh->do(q{UPDATE assessment_attempt_items SET presented_at=COALESCE(presented_at,CAST(strftime('%s','now') AS INTEGER))
           WHERE attempt_id=? AND ?='open'}, undef, $attempt, $record->{state});
        # Column names are selected exclusively from the fixed language allowlist.
        my $items = $dbh->selectall_arrayref(qq{
           SELECT sequence,prompt_$language AS prompt,choice1_$language AS choice1,choice2_$language AS choice2,
                  choice3_$language AS choice3,choice4_$language AS choice4,selected_choice
           FROM assessment_attempt_items WHERE attempt_id=? ORDER BY sequence
        }, { Slice => {} }, $attempt);
        $record->{questions} = $items;
        return $record;
    });
}

sub answer {
    my ($self, %args) = @_;
    my $learner = valid_id($args{learner_id});
    my $attempt = valid_id($args{attempt_id});
    my $sequence = valid_id($args{sequence});
    my $choice = valid_id($args{choice});
    croak 'invalid answer' if $sequence > 10 || $choice > 4;
    return $self->_transaction(sub {
        my $dbh = $self->{dbh};
        require_learner_admitted($dbh, $learner);
        my $current=$dbh->selectrow_hashref(q{SELECT class_id FROM assessment_attempts WHERE id=? AND learner_id=? AND state='open' AND invalidated=0},undef,$attempt,$learner) or croak 'attempt unavailable';
        _require_class_membership($dbh,$learner,$current->{class_id});
        my $changed = $dbh->do(q{UPDATE assessment_attempt_items SET selected_choice=?, answered_at=CAST(strftime('%s','now') AS INTEGER) WHERE attempt_id=? AND sequence=?
           AND presented_at IS NOT NULL AND EXISTS(SELECT 1 FROM assessment_attempts a JOIN academy_lessons l ON l.id=a.lesson_id JOIN academy_progress p ON p.learner_id=a.learner_id AND p.lesson_id=l.id WHERE a.id=? AND a.learner_id=? AND a.state='open' AND a.invalidated=0 AND l.student_available=1 AND l.assessment_enabled=1 AND p.unlocked=1 AND CAST(strftime('%s','now') AS INTEGER) >= assessment_attempt_items.presented_at + a.answer_wait_seconds)},
           undef, $choice, $attempt, $sequence, $attempt, $learner);
        croak 'attempt unavailable' unless $changed == 1;
        return 1;
    });
}

sub grade {
    my ($self, %args) = @_;
    my $learner = valid_id($args{learner_id});
    my $attempt = valid_id($args{attempt_id});
    return $self->_transaction(sub {
        my $dbh = $self->{dbh};
        require_learner_admitted($dbh, $learner);
        my $record = $dbh->selectrow_hashref('SELECT state,score,result,lesson_id,class_id FROM assessment_attempts WHERE id=? AND learner_id=? AND invalidated=0', undef, $attempt, $learner)
          or croak 'attempt unavailable';
        _require_class_membership($dbh,$learner,$record->{class_id});
        return {score => $record->{score}, result => $record->{result}} if $record->{state} eq 'graded';
        my ($available) = $dbh->selectrow_array(q{SELECT 1 FROM academy_lessons l JOIN academy_progress p ON p.lesson_id=l.id WHERE l.id=? AND p.learner_id=? AND p.unlocked=1 AND l.student_available=1 AND l.assessment_enabled=1}, undef, $record->{lesson_id}, $learner);
        croak 'assessment unavailable' unless $available;
        my ($total, $answered, $score) = $dbh->selectrow_array(q{
            SELECT COUNT(*), COUNT(selected_choice), COALESCE(SUM(CASE WHEN selected_choice=correct_choice THEN 1 ELSE 0 END),0)
            FROM assessment_attempt_items WHERE attempt_id=?
        }, undef, $attempt);
        croak 'all ten answers required' unless $total == 10 && $answered == 10;
        my $result = $score < 8 ? 'FAIL' : $score == 8 ? 'PASS' : $score == 9 ? 'ALMOST PERFECT' : 'PERFECT';
        $dbh->do(q{UPDATE assessment_attempts SET state='graded',score=?,result=?,graded_at=CAST(strftime('%s','now') AS INTEGER) WHERE id=?}, undef, $score, $result, $attempt);
        if ($score >= 8) {
            $dbh->do(q{INSERT INTO academy_progress(learner_id,lesson_id,unlocked)
              SELECT ?,next_lesson_id,1 FROM academy_lessons WHERE id=? AND next_lesson_id IS NOT NULL
              ON CONFLICT(learner_id,lesson_id) DO UPDATE SET unlocked=1}, undef, $learner, $record->{lesson_id});
            # Award processing must not invalidate an otherwise successful
            # assessment or undo the existing lesson unlock. A nested
            # savepoint rolls back any partial awards on failure; the learner
            # can retry reconciliation from the achievements page.
            my $awards_ok = eval {
                $self->{achievements}->_transaction(sub {
                    $self->{achievements}->_sync_in_transaction($learner);
                });
                1;
            };
            warn "Achievement update failed; award remains pending\n" unless $awards_ok;
        }
        return { score => $score, result => $result };
    });
}

1;
