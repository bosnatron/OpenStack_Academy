package Academy::StudyTime;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_learner_admitted);

# Study timing is separate from the assessment's optional waiting rules.
# A running clock continues until the learner pauses it, including after the
# browser is closed. This records elapsed time, not proof of active attention.
sub _eligible {
    my ($self,$learner,$lesson)=@_;
    my $dbh=$self->{dbh};
    require_learner_admitted($dbh,$learner);
    my ($ok)=$dbh->selectrow_array(q{SELECT 1 FROM academy_lessons l
      LEFT JOIN academy_progress p ON p.lesson_id=l.id AND p.learner_id=?
      WHERE l.id=? AND l.student_available=1
        AND COALESCE(p.unlocked,CASE WHEN l.position=1 THEN 1 ELSE 0 END)=1},undef,$learner,$lesson);
    croak 'lesson unavailable' unless $ok;
}
sub _snapshot {
    my ($self,$learner,$lesson,$now)=@_;
    my $row=$self->{dbh}->selectrow_hashref(q{SELECT started_at,accumulated_seconds,running_since,revision
      FROM academy_study_time WHERE learner_id=? AND lesson_id=?},undef,$learner,$lesson);
    croak 'study time unavailable' unless $row;
    my $delta=defined($row->{running_since}) && $now>$row->{running_since} ? $now-$row->{running_since} : 0;
    return {started_at=>0+$row->{started_at},total_seconds=>0+$row->{accumulated_seconds}+$delta,
      running=>defined($row->{running_since})?1:0,revision=>0+$row->{revision},observed_at=>0+$now};
}
sub start {
    my ($self,%args)=@_;my $learner=valid_id($args{learner_id});my $lesson=valid_id($args{lesson_id});
    return $self->_transaction(sub {
      $self->_eligible($learner,$lesson);my $now=int(time);
      $self->{dbh}->do(q{INSERT INTO academy_study_time(learner_id,lesson_id,started_at,running_since)
        VALUES(?,?,?,?) ON CONFLICT(learner_id,lesson_id) DO NOTHING},undef,$learner,$lesson,$now,$now);
      # Keep the optional questionnaire waiting rule in step with the first
      # recorded lesson start. An existing start is never overwritten.
      $self->{dbh}->do(q{INSERT OR IGNORE INTO academy_study_sessions(learner_id,lesson_id,started_at)
        SELECT learner_id,lesson_id,started_at FROM academy_study_time
        WHERE learner_id=? AND lesson_id=?},undef,$learner,$lesson);
      return $self->_snapshot($learner,$lesson,$now);
    });
}
sub change {
    my ($self,%args)=@_;my $learner=valid_id($args{learner_id});my $lesson=valid_id($args{lesson_id});my $revision=valid_id($args{revision});
    my $action=$args{action};croak 'invalid action' unless defined($action) && !ref($action) && ($action eq 'pause' || $action eq 'resume');
    return $self->_transaction(sub {
      $self->_eligible($learner,$lesson);my $dbh=$self->{dbh};my $now=int(time);
      my $row=$dbh->selectrow_hashref('SELECT running_since,revision FROM academy_study_time WHERE learner_id=? AND lesson_id=?',undef,$learner,$lesson);
      croak 'study time unavailable' unless $row && $row->{revision}==$revision;
      if ($action eq 'pause' && defined($row->{running_since})) {
        my $delta=$now>$row->{running_since}?$now-$row->{running_since}:0;
        $dbh->do('UPDATE academy_study_time SET accumulated_seconds=accumulated_seconds+?,running_since=NULL,revision=revision+1 WHERE learner_id=? AND lesson_id=?',undef,$delta,$learner,$lesson);
      } elsif ($action eq 'resume' && !defined($row->{running_since})) {
        $dbh->do('UPDATE academy_study_time SET running_since=?,revision=revision+1 WHERE learner_id=? AND lesson_id=?',undef,$now,$learner,$lesson);
      }
      return $self->_snapshot($learner,$lesson,$now);
    });
}
1;
