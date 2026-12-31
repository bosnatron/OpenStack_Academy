package Academy::Achievements;
use strict;
use warnings;
use Carp qw(croak);
use DBI ();
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_active_role require_ceo_admin require_learner_admitted);
use Academy::AchievementCatalog;
use Academy::Assessment ();
use Academy::School ();
use Academy::SQLiteCompat ();

# Internal service: actor identities must come from trusted server-side sessions.
# No terminal activity is collected. Submitted work is voluntary, plain text.
sub new {
    my ($class,%args)=@_;
    my $self=$class->SUPER::new(%args);
    $self->{ceo_account_id}=$args{ceo_account_id};
    return $self;
}
sub _competency {
    my ($id)=@_;
    return Academy::AchievementCatalog->competency($id)->{id};
}
sub _text {
    my ($v,$max)=@_;
    croak 'invalid submitted text' unless defined($v) && !ref($v) && length($v)<=$max
      && $v =~ /\S/ && $v !~ /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/;
    return $v;
}
sub _encode {
    my ($dbh,@values)=@_;
    my ($enc)=$dbh->selectrow_array('PRAGMA encoding');
    croak 'unsupported database encoding' unless defined($enc) && $enc =~ /\A(?:UTF-8|UTF-16le|UTF-16be)\z/;
    return [$enc,map {Academy::SQLiteCompat::encode_database_text($_,$enc)} @values];
}
sub _read_text {
    my ($dbh,$bytes)=@_;
    my ($enc)=$dbh->selectrow_array('PRAGMA encoding');
    my ($ok,$value)=Academy::SQLiteCompat::decode_database_blob($bytes,$enc);
    croak 'stored work unavailable' unless $ok;
    return $value;
}
sub _verify {
    my ($dbh,$table,$id,$fields,$encoded,$expected)=@_;
    croak 'invalid verification target' unless $table eq 'academy_practical_rubrics' || $table eq 'academy_practical_submissions';
    my %allowed=map {$_=>1} qw(instructions_bs instructions_en submitted_work);
    croak 'invalid verification field' if grep {!$allowed{$_}} @$fields;
    my $sql='SELECT '.join(',',map {"CAST($_ AS BLOB) AS raw_$_,typeof($_) AS type_$_"} @$fields)." FROM $table WHERE id=?";
    my $row=$dbh->selectrow_hashref($sql,undef,$id) or croak 'stored work unavailable';
    for my $i (0..$#$fields) {
        my $f=$fields->[$i];
        croak 'stored work unavailable' unless ($row->{"type_$f"}//'') eq 'text' && defined($row->{"raw_$f"}) && $row->{"raw_$f"} eq $encoded->[$i+1];
        my ($ok,$v)=Academy::SQLiteCompat::decode_database_blob($row->{"raw_$f"},$encoded->[0]);
        croak 'stored work unavailable' unless $ok && $v eq $expected->[$i];
    }
}
sub create_rubric {
    my ($self,%a)=@_;my $actor=valid_id($a{administrator_id});my $comp=_competency($a{competency_id});
    my @values=map {_text($_,20000)} @a{qw(instructions_bs instructions_en)};
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_ceo_admin($dbh,$actor,$self->{ceo_account_id});
        croak 'competency unavailable' unless $dbh->selectrow_array('SELECT 1 FROM academy_competency_bindings WHERE competency_id=?',undef,$comp);
        my ($version)=$dbh->selectrow_array('SELECT COALESCE(MAX(version),0)+1 FROM academy_practical_rubrics WHERE competency_id=?',undef,$comp);
        my $bytes=_encode($dbh,@values);
        my $sth=$dbh->prepare(q{INSERT INTO academy_practical_rubrics(competency_id,version,instructions_bs,instructions_en,authored_by) VALUES(?,?,CAST(? AS TEXT),CAST(? AS TEXT),?)});
        $sth->bind_param(1,$comp);$sth->bind_param(2,$version);$sth->bind_param(3,$bytes->[1],DBI::SQL_BLOB());$sth->bind_param(4,$bytes->[2],DBI::SQL_BLOB());$sth->bind_param(5,$actor);$sth->execute;
        my $id=$dbh->sqlite_last_insert_rowid;
        $dbh->do(q{INSERT INTO academy_rubric_audit(rubric_id,actor_id,action) VALUES(?,?,'draft')},undef,$id,$actor);
        _verify($dbh,'academy_practical_rubrics',$id,[qw(instructions_bs instructions_en)],$bytes,\@values);
        return $id;
    });
}
sub update_rubric {
    my ($self,%a)=@_;my $actor=valid_id($a{administrator_id});my $id=valid_id($a{rubric_id});my $revision=valid_id($a{expected_revision});
    my @values=map {_text($_,20000)} @a{qw(instructions_bs instructions_en)};
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_ceo_admin($dbh,$actor,$self->{ceo_account_id});my $bytes=_encode($dbh,@values);
        my $sth=$dbh->prepare(q{UPDATE academy_practical_rubrics SET instructions_bs=CAST(? AS TEXT),instructions_en=CAST(? AS TEXT),revision=revision+1 WHERE id=? AND revision=? AND status='draft'});
        $sth->bind_param(1,$bytes->[1],DBI::SQL_BLOB());$sth->bind_param(2,$bytes->[2],DBI::SQL_BLOB());$sth->bind_param(3,$id);$sth->bind_param(4,$revision);my $n=$sth->execute;
        croak 'rubric unavailable or changed' unless $n==1;
        $dbh->do(q{INSERT INTO academy_rubric_audit(rubric_id,actor_id,action) VALUES(?,?,'update')},undef,$id,$actor);
        _verify($dbh,'academy_practical_rubrics',$id,[qw(instructions_bs instructions_en)],$bytes,\@values);return 1;
    });
}
sub approve_rubric {
    my ($self,%a)=@_;my $actor=valid_id($a{administrator_id});my $id=valid_id($a{rubric_id});my $revision=valid_id($a{expected_revision});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_ceo_admin($dbh,$actor,$self->{ceo_account_id});
        my $row=$dbh->selectrow_hashref(q{SELECT competency_id,CAST(instructions_bs AS BLOB) AS bs,CAST(instructions_en AS BLOB) AS en FROM academy_practical_rubrics WHERE id=? AND revision=? AND status='draft'},undef,$id,$revision) or croak 'rubric unavailable or changed';
        _text(_read_text($dbh,$row->{bs}),20000);_text(_read_text($dbh,$row->{en}),20000);
        my ($old)=$dbh->selectrow_array(q{SELECT id FROM academy_practical_rubrics WHERE competency_id=? AND status='approved'},undef,$row->{competency_id});
        if ($old) {$dbh->do(q{UPDATE academy_practical_submissions SET status='superseded',revision=revision+1 WHERE rubric_id=? AND status='pending'},undef,$old);$dbh->do(q{UPDATE academy_practical_rubrics SET status='withdrawn',revision=revision+1 WHERE id=?},undef,$old);$dbh->do(q{INSERT INTO academy_rubric_audit(rubric_id,actor_id,action) VALUES(?,?,'withdraw')},undef,$old,$actor)}
        my $n=$dbh->do(q{UPDATE academy_practical_rubrics SET status='approved',approved_by=?,approved_at=CAST(strftime('%s','now') AS INTEGER),revision=revision+1 WHERE id=? AND revision=? AND status='draft'},undef,$actor,$id,$revision);
        croak 'rubric unavailable or changed' unless $n==1;
        $dbh->do(q{INSERT INTO academy_rubric_audit(rubric_id,actor_id,action) VALUES(?,?,'approve')},undef,$id,$actor);return 1;
    });
}
sub withdraw_rubric {
    my ($self,%a)=@_;my $actor=valid_id($a{administrator_id});my $id=valid_id($a{rubric_id});my $revision=valid_id($a{expected_revision});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_ceo_admin($dbh,$actor,$self->{ceo_account_id});
        my $n=$dbh->do(q{UPDATE academy_practical_rubrics SET status='withdrawn',revision=revision+1 WHERE id=? AND revision=? AND status='approved'},undef,$id,$revision);
        croak 'rubric unavailable or changed' unless $n==1;
        $dbh->do(q{UPDATE academy_practical_submissions SET status='superseded',revision=revision+1 WHERE rubric_id=? AND status='pending'},undef,$id);
        $dbh->do(q{INSERT INTO academy_rubric_audit(rubric_id,actor_id,action) VALUES(?,?,'withdraw')},undef,$id,$actor);return 1;
    });
}
sub admin_rubrics {
    my ($self,%a)=@_;my $actor=valid_id($a{administrator_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_ceo_admin($dbh,$actor,$self->{ceo_account_id});
        my $rows=$dbh->selectall_arrayref(q{SELECT id,competency_id,version,revision,status,CAST(instructions_bs AS BLOB) AS bs,CAST(instructions_en AS BLOB) AS en FROM academy_practical_rubrics ORDER BY competency_id,version},{Slice=>{}});
        for my $r (@$rows) {$r->{instructions_bs}=_read_text($dbh,delete $r->{bs});$r->{instructions_en}=_read_text($dbh,delete $r->{en})}
        return {rubrics=>$rows,competencies=>Academy::AchievementCatalog->competencies};
    });
}
sub submit {
    my ($self,%a)=@_;my $learner=valid_id($a{learner_id});my $class=valid_id($a{class_id});my $comp=_competency($a{competency_id});my $work=_text($a{submitted_work},20000);
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_learner_admitted($dbh,$learner);Academy::Assessment::_require_class_membership($dbh,$learner,$class);
        my $rubric=$dbh->selectrow_hashref(q{SELECT r.id FROM academy_practical_rubrics r JOIN academy_competency_bindings b ON b.competency_id=r.competency_id JOIN academy_lessons l ON l.id=b.lesson_id LEFT JOIN academy_progress p ON p.lesson_id=l.id AND p.learner_id=? WHERE r.competency_id=? AND r.status='approved' AND l.student_available=1 AND COALESCE(p.unlocked,CASE WHEN l.position=1 THEN 1 ELSE 0 END)=1},undef,$learner,$comp) or croak 'practical unavailable';
        croak 'practical already completed' if $dbh->selectrow_array(q{SELECT 1 FROM academy_achievements WHERE learner_id=? AND competency_id=?},undef,$learner,$comp) || $dbh->selectrow_array(q{SELECT 1 FROM academy_practical_submissions WHERE learner_id=? AND competency_id=? AND rubric_id=? AND status='approved'},undef,$learner,$comp,$rubric->{id});
        my $bytes=_encode($dbh,$work);my $sth=$dbh->prepare(q{INSERT INTO academy_practical_submissions(competency_id,rubric_id,learner_id,class_id,submitted_work) VALUES(?,?,?,?,CAST(? AS TEXT))});
        $sth->bind_param(1,$comp);$sth->bind_param(2,$rubric->{id});$sth->bind_param(3,$learner);$sth->bind_param(4,$class);$sth->bind_param(5,$bytes->[1],DBI::SQL_BLOB());$sth->execute;
        my $id=$dbh->sqlite_last_insert_rowid;_verify($dbh,'academy_practical_submissions',$id,['submitted_work'],$bytes,[$work]);return $id;
    });
}
sub professor_submissions {
    my ($self,%a)=@_;my $professor=valid_id($a{professor_id});my $class=valid_id($a{class_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};Academy::School::_owned_class($dbh,$professor,$class);
        my $rows=$dbh->selectall_arrayref(q{SELECT s.id,s.competency_id,s.learner_id,s.revision,s.status,CAST(s.submitted_work AS BLOB) AS raw_work,CAST(rub.instructions_bs AS BLOB) AS raw_bs,CAST(rub.instructions_en AS BLOB) AS raw_en FROM academy_practical_submissions s JOIN academy_practical_rubrics rub ON rub.id=s.rubric_id AND rub.status='approved' JOIN academy_class_members m ON m.class_id=s.class_id AND m.learner_id=s.learner_id JOIN academy_accounts a ON a.id=s.learner_id AND a.active=1 AND a.identity_verified=1 JOIN academy_account_roles r ON r.account_id=s.learner_id AND r.role='learner' AND r.status='active' WHERE s.class_id=? AND s.status='pending' AND EXISTS(SELECT 1 FROM academy_invitations i WHERE i.class_id=s.class_id AND i.used_by=s.learner_id AND i.state='used') ORDER BY s.id},{Slice=>{}},$class);
        for my $r (@$rows) {$r->{submitted_work}=_read_text($dbh,delete $r->{raw_work});$r->{instructions_bs}=_read_text($dbh,delete $r->{raw_bs});$r->{instructions_en}=_read_text($dbh,delete $r->{raw_en})}
        return $rows;
    });
}
sub review {
    my ($self,%a)=@_;my $professor=valid_id($a{professor_id});my $id=valid_id($a{submission_id});my $revision=valid_id($a{expected_revision});my $decision=$a{decision};
    croak 'invalid decision' unless defined($decision) && !ref($decision) && ($decision eq 'approved' || $decision eq 'rejected');
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};
        my $row=$dbh->selectrow_hashref(q{SELECT s.learner_id,s.class_id,s.rubric_id,CAST(s.submitted_work AS BLOB) AS raw_work FROM academy_practical_submissions s JOIN academy_practical_rubrics r ON r.id=s.rubric_id AND r.competency_id=s.competency_id AND r.status='approved' WHERE s.id=? AND s.revision=? AND s.status='pending'},undef,$id,$revision) or croak 'submission unavailable or changed';
        Academy::School::_owned_class($dbh,$professor,$row->{class_id});require_active_role($dbh,$row->{learner_id},'learner');Academy::Assessment::_require_class_membership($dbh,$row->{learner_id},$row->{class_id});
        croak 'self-review unavailable' if $professor==$row->{learner_id};_text(_read_text($dbh,$row->{raw_work}),20000);
        my $n=$dbh->do(q{UPDATE academy_practical_submissions SET status=?,reviewed_by=?,reviewed_at=CAST(strftime('%s','now') AS INTEGER),revision=revision+1 WHERE id=? AND revision=? AND status='pending'},undef,$decision,$professor,$id,$revision);
        croak 'submission unavailable or changed' unless $n==1;
        $self->_sync_in_transaction($row->{learner_id}) if $decision eq 'approved';return 1;
    });
}
sub _approved_attempt {
    my ($self,$learner,$lesson)=@_;my $dbh=$self->{dbh};
    my $attempts=$dbh->selectall_arrayref(q{SELECT id,class_id,score FROM assessment_attempts WHERE learner_id=? AND lesson_id=? AND state='graded' AND invalidated=0 AND score>=8 ORDER BY id},{Slice=>{}},$learner,$lesson);
    for my $a (@$attempts) {
        my $ok=eval {Academy::Assessment::_require_class_membership($dbh,$learner,$a->{class_id});1};
        if (!$ok) {my $e=$@;die $e unless $e =~ /\A(?:class unavailable|independent admission unavailable)/;next}
        my ($total,$score,$bad)=$dbh->selectrow_array(q{SELECT COUNT(*),COALESCE(SUM(CASE WHEN i.selected_choice=i.correct_choice THEN 1 ELSE 0 END),0),COALESCE(SUM(CASE WHEN q.id IS NULL OR q.approved<>1 OR q.lesson_id<>? OR i.selected_choice IS NULL OR i.correct_choice<>q.correct_choice OR i.prompt_bs IS NOT q.prompt_bs OR i.prompt_en IS NOT q.prompt_en OR i.choice1_bs IS NOT q.choice1_bs OR i.choice1_en IS NOT q.choice1_en OR i.choice2_bs IS NOT q.choice2_bs OR i.choice2_en IS NOT q.choice2_en OR i.choice3_bs IS NOT q.choice3_bs OR i.choice3_en IS NOT q.choice3_en OR i.choice4_bs IS NOT q.choice4_bs OR i.choice4_en IS NOT q.choice4_en THEN 1 ELSE 0 END),0) FROM assessment_attempt_items i LEFT JOIN assessment_questions q ON q.id=i.question_id WHERE i.attempt_id=?},undef,$lesson,$a->{id});
        return $a->{id} if $total==10 && $score==$a->{score} && $score>=8 && !$bad;
    }
    return;
}
sub _sync_in_transaction {
    my ($self,$learner)=@_;my $dbh=$self->{dbh};require_learner_admitted($dbh,$learner);
    for my $item (@{Academy::AchievementCatalog->competencies}) {
        my $comp=$item->{id};next if $dbh->selectrow_array('SELECT 1 FROM academy_achievements WHERE learner_id=? AND competency_id=?',undef,$learner,$comp);
        my $row=$dbh->selectrow_hashref(q{SELECT l.id FROM academy_competency_bindings b JOIN academy_lessons l ON l.id=b.lesson_id JOIN academy_progress p ON p.lesson_id=l.id AND p.learner_id=? WHERE b.competency_id=? AND l.student_available=1 AND l.assessment_enabled=1 AND p.unlocked=1},undef,$learner,$comp) or next;
        my ($count)=$dbh->selectrow_array('SELECT COUNT(*) FROM assessment_questions WHERE lesson_id=? AND approved=1',undef,$row->{id});
        next if $count<($comp eq 'linux.safe_start' ? 10 : 100);
        my ($submission)=$dbh->selectrow_array(q{SELECT s.id FROM academy_practical_submissions s JOIN academy_practical_rubrics r ON r.id=s.rubric_id AND r.competency_id=s.competency_id AND r.status='approved' WHERE s.learner_id=? AND s.competency_id=? AND s.status='approved' AND s.reviewed_by IS NOT NULL AND s.reviewed_at IS NOT NULL ORDER BY s.id LIMIT 1},undef,$learner,$comp);
        next unless $submission;my $attempt=$self->_approved_attempt($learner,$row->{id});next unless $attempt;
        $dbh->do('INSERT OR IGNORE INTO academy_achievements(learner_id,competency_id,submission_id,assessment_attempt_id) VALUES(?,?,?,?)',undef,$learner,$comp,$submission,$attempt);
    }
    my $ids=$dbh->selectcol_arrayref('SELECT competency_id FROM academy_achievements WHERE learner_id=?',undef,$learner);my %earned=map {$_=>1} @$ids;
    for my $medal (@{Academy::AchievementCatalog->medals}) {
        next if grep {!$earned{$_}} @{$medal->{prerequisites}};
        $dbh->do('INSERT OR IGNORE INTO academy_achievement_medals(learner_id,medal_id) VALUES(?,?)',undef,$learner,$medal->{id});
    }
    return 1;
}
sub reconcile {
    my ($self,%a)=@_;my $learner=valid_id($a{learner_id});
    return $self->_transaction(sub {$self->_sync_in_transaction($learner)});
}
sub overview {
    my ($self,%a)=@_;my $learner=valid_id($a{learner_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_learner_admitted($dbh,$learner);
        my $rows=$dbh->selectall_arrayref(q{SELECT b.competency_id,b.lesson_id,l.student_available,l.assessment_enabled,r.id AS rubric_id,CAST(r.instructions_bs AS BLOB) AS bs,CAST(r.instructions_en AS BLOB) AS en,CASE WHEN a.learner_id IS NOT NULL THEN 1 ELSE 0 END AS earned FROM academy_competency_bindings b JOIN academy_lessons l ON l.id=b.lesson_id LEFT JOIN academy_practical_rubrics r ON r.competency_id=b.competency_id AND r.status='approved' LEFT JOIN academy_achievements a ON a.competency_id=b.competency_id AND a.learner_id=?},{Slice=>{}},$learner);
        my %by=map {$_->{competency_id}=>$_} @$rows;my @items;
        for my $item (@{Academy::AchievementCatalog->competencies}) {
            my $r=$by{$item->{id}};my $out={%$item,earned=>$r && $r->{earned}?1:0,available=>0};
            if ($r) {
                my ($cnt)=$dbh->selectrow_array('SELECT COUNT(*) FROM assessment_questions WHERE lesson_id=? AND approved=1',undef,$r->{lesson_id});
                my ($progress)=$dbh->selectrow_array(q{SELECT COALESCE(p.unlocked,CASE WHEN l.position=1 AND l.student_available=1 THEN 1 ELSE 0 END) FROM academy_lessons l LEFT JOIN academy_progress p ON p.lesson_id=l.id AND p.learner_id=? WHERE l.id=?},undef,$learner,$r->{lesson_id});
                my ($submission_status)=$dbh->selectrow_array(q{SELECT status FROM academy_practical_submissions WHERE learner_id=? AND competency_id=? AND rubric_id=? ORDER BY id DESC LIMIT 1},undef,$learner,$item->{id},$r->{rubric_id});
                $out->{submission_status}=$submission_status if defined $submission_status;
                $out->{available}=1 if $r->{student_available} && $r->{assessment_enabled} && $progress && $r->{rubric_id} && $cnt>=($item->{id} eq 'linux.safe_start'?10:100);
                if ($out->{available}) {$out->{rubric_bs}=_read_text($dbh,$r->{bs});$out->{rubric_en}=_read_text($dbh,$r->{en})}
            }
            push @items,$out;
        }
        my $ids=$dbh->selectcol_arrayref('SELECT medal_id FROM academy_achievement_medals WHERE learner_id=?',undef,$learner);my %medals=map {$_=>1} @$ids;
        my @m=map {{%$_,earned=>$medals{$_->{id}}?1:0}} @{Academy::AchievementCatalog->medals};
        return {achievements=>\@items,medals=>\@m};
    });
}
1;
