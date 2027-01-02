package Academy::StudyTime;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_learner_admitted);

# Study timing is separate from the assessment's optional waiting rules.
# Only intervals confirmed by a visible, active lesson page are accumulated.
sub _now { return int(time) }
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
    my ($running)=$self->{dbh}->selectrow_array(q{SELECT EXISTS(SELECT 1 FROM academy_study_activity_tabs
      WHERE learner_id=? AND lesson_id=? AND closed=0 AND last_seen>=? AND last_interaction+300>CAST(? AS INTEGER))},undef,$learner,$lesson,$now-25,$now);
    return {started_at=>0+$row->{started_at},total_seconds=>0+$row->{accumulated_seconds},
      running=>$running?1:0,revision=>0+$row->{revision},observed_at=>0+$now};
}
sub start {
    my ($self,%args)=@_;my $learner=valid_id($args{learner_id});my $lesson=valid_id($args{lesson_id});
    return $self->_transaction(sub {
      $self->_eligible($learner,$lesson);my $now=_now();
      $self->{dbh}->do(q{INSERT INTO academy_study_time(learner_id,lesson_id,started_at,running_since)
        VALUES(?,?,?,NULL) ON CONFLICT(learner_id,lesson_id) DO NOTHING},undef,$learner,$lesson,$now);
      # Keep the optional questionnaire waiting rule in step with the first
      # recorded lesson start. An existing start is never overwritten.
      $self->{dbh}->do(q{INSERT OR IGNORE INTO academy_study_sessions(learner_id,lesson_id,started_at)
        SELECT learner_id,lesson_id,started_at FROM academy_study_time
        WHERE learner_id=? AND lesson_id=?},undef,$learner,$lesson);
      return $self->_snapshot($learner,$lesson,$now);
    });
}
sub change {
    croak 'manual study timer unavailable';
}
sub activity {
    my ($self,%args)=@_;my $learner=valid_id($args{learner_id});my $lesson=valid_id($args{lesson_id});
    my $token=$args{tab_token};my $seq=valid_id($args{sequence});my $action=$args{action};
    croak 'invalid activity' unless defined($token) && !ref($token) && $token =~ /\A[0-9a-f]{32}\z/
      && defined($action) && !ref($action) && $action =~ /\A(?:open|heartbeat|interaction|close)\z/;
    return $self->_transaction(sub {
      $self->_eligible($learner,$lesson);my $dbh=$self->{dbh};my $now=_now();
      # A page may close before its open response provides a server clock
      # anchor. Zero on a close is a conservative, unanchored stop marker.
      my $unanchored=$action eq 'close' && defined($args{event_at}) && !ref($args{event_at}) && $args{event_at} eq '0';
      my $event=$now;
      if (defined($args{event_at}) && $action ne 'open' && !$unanchored) {
        $event=valid_id($args{event_at});$event=$now if $event>$now;
      }
      $dbh->do('DELETE FROM academy_study_activity_tabs WHERE last_seen<?',undef,$now-600);
      my $row=$dbh->selectrow_hashref(q{SELECT lesson_id,last_seen,last_interaction,sequence,closed
        FROM academy_study_activity_tabs WHERE learner_id=? AND tab_token=?},undef,$learner,$token);
      if (!$row) {
        croak 'activity unavailable' unless ($action eq 'open' && $seq==1) || ($unanchored && $seq>=2);
        $self->start(learner_id=>$learner,lesson_id=>$lesson);
        $dbh->do(q{INSERT INTO academy_study_activity_tabs(learner_id,lesson_id,tab_token,last_seen,last_interaction,sequence,closed)
          VALUES(?,?,?,?,?,?,?)},undef,$learner,$lesson,$token,$now,$now,$seq,$unanchored?1:0);
        $dbh->do('INSERT OR IGNORE INTO academy_study_activity_clock(learner_id,last_accounted) VALUES(?,?)',undef,$learner,$now);
        return $self->_snapshot($learner,$lesson,$now);
      }
      croak 'activity unavailable' unless $row->{lesson_id}==$lesson;
      return $self->_snapshot($learner,$lesson,$now) if $seq <= $row->{sequence};
      $event=$row->{last_seen} if $unanchored;
      croak 'activity unavailable' if $row->{closed} || $action eq 'open' || $event<$row->{last_seen};
      my ($accounted)=$dbh->selectrow_array('SELECT last_accounted FROM academy_study_activity_clock WHERE learner_id=?',undef,$learner);
      croak 'activity unavailable' unless defined $accounted;
      # Gaps beyond the heartbeat tolerance are not credited: a suspended or
      # terminated browser cannot cause time to be counted after it closed.
      if ($event-$row->{last_seen}<=25) {
        my $end=$event<$row->{last_interaction}+300 ? $event : $row->{last_interaction}+300;
        my $begin=$row->{last_seen}>$accounted ? $row->{last_seen} : $accounted;
        if ($end>$begin) {
          $dbh->do(q{UPDATE academy_study_time SET accumulated_seconds=accumulated_seconds+?,revision=revision+1
            WHERE learner_id=? AND lesson_id=?},undef,$end-$begin,$learner,$lesson);
          $dbh->do('UPDATE academy_study_activity_clock SET last_accounted=? WHERE learner_id=?',undef,$end,$learner);
        }
      }
      my $interaction=$action eq 'interaction' ? $event : $row->{last_interaction};
      $dbh->do(q{UPDATE academy_study_activity_tabs SET last_seen=?,last_interaction=?,sequence=?,closed=?
        WHERE learner_id=? AND tab_token=?},undef,$event,$interaction,$seq,$action eq 'close'?1:0,$learner,$token);
      return $self->_snapshot($learner,$lesson,$now);
    });
}
1;
