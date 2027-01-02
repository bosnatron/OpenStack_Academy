package Academy::AdminInventory;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_active_role require_ceo_admin learner_admitted);
use Academy::QuestionAccess qw(ordinary_draft_clause);
use Academy::SQLiteCompat ();

sub new {
    my ($class,%args)=@_;
    my $self=$class->SUPER::new(%args);
    $self->{ceo_account_id}=$args{ceo_account_id};
    return $self;
}

# These are deliberately explicit projections: secrets, authentication
# tokens, verification codes and password hashes are never returned.
my %queries=(
    accounts => q{SELECT a.id,a.active,a.identity_verified,a.auth_generation,a.registered_at,i.username,i.contact_email,
      COALESCE((SELECT status FROM academy_independent_admission d WHERE d.learner_id=a.id),'pending') AS admission_status,
      COALESCE((SELECT revision FROM academy_independent_admission d WHERE d.learner_id=a.id),0) AS admission_revision,
      EXISTS(SELECT 1 FROM academy_learners l WHERE l.id=a.id) AS learner_account,
      COALESCE((SELECT status FROM academy_account_roles r WHERE r.account_id=a.id AND r.role='administrator'),'none') AS administrator_status
      FROM academy_accounts a LEFT JOIN academy_local_identities i ON i.account_id=a.id
      WHERE a.id>? ORDER BY a.id LIMIT ?},
    professor_requests => q{SELECT r.account_id AS id,r.status,v.status AS verification_status,v.reviewed_at,i.username,a.auth_generation
      FROM academy_account_roles r JOIN academy_accounts a ON a.id=r.account_id LEFT JOIN academy_professor_verifications v ON v.professor_id=r.account_id
      LEFT JOIN academy_local_identities i ON i.account_id=r.account_id
      WHERE r.role='professor' AND r.account_id>? ORDER BY r.account_id LIMIT ?},
    classes => q{SELECT c.id,c.professor_id,c.school,c.city,c.grade,c.academic_year,c.language,c.course,c.capacity,c.active,c.revision,
      (SELECT COUNT(*) FROM academy_class_members m WHERE m.class_id=c.id) AS members
      FROM academy_classes c WHERE c.id>? ORDER BY c.id LIMIT ?},
    invitations => q{SELECT i.id,i.class_id,i.expires_at,i.state,i.used_by
      FROM academy_invitations i WHERE i.id>? ORDER BY i.id LIMIT ?},
    lessons => q{SELECT id,position,next_lesson_id,assessment_enabled,assessment_revision,timing_revision,student_available,study_wait_seconds,answer_wait_seconds
      FROM academy_lessons WHERE id>? ORDER BY id LIMIT ?},
    study_times => q{SELECT s.id,s.learner_id,s.lesson_id,s.started_at,s.accumulated_seconds AS total_seconds,
      (SELECT COALESCE(SUM(all_s.accumulated_seconds),0) FROM academy_study_time all_s WHERE all_s.learner_id=s.learner_id) AS overall_seconds,
      a.registered_at,i.username FROM academy_study_time s
      JOIN academy_accounts a ON a.id=s.learner_id LEFT JOIN academy_local_identities i ON i.account_id=s.learner_id
      WHERE s.id>? ORDER BY s.id LIMIT ?},
    results => q{SELECT id,learner_id,lesson_id,class_id,state,invalidated,score,result,started_at,graded_at
      FROM assessment_attempts WHERE id>? ORDER BY id LIMIT ?},
    questions => q{SELECT id,lesson_id,approved,revision,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,
      choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice FROM assessment_questions WHERE id>? ORDER BY id LIMIT ?},
    materials => q{SELECT id,lesson_id,kind,status,revision,
      CAST(title_bs AS BLOB) AS raw_title_bs,CAST(title_en AS BLOB) AS raw_title_en,
      CAST(body_bs AS BLOB) AS raw_body_bs,CAST(body_en AS BLOB) AS raw_body_en
      FROM academy_teaching_materials WHERE id>? ORDER BY id LIMIT ?},
);
sub summary {
    my ($self,%args)=@_;
    croak 'invalid request' if grep {$_ ne 'administrator_id'} keys %args;
    my $admin=valid_id($args{administrator_id});
    return $self->_transaction(sub {
        my $db=$self->{dbh};
        require_active_role($db,$admin,'administrator');
        my ($total)=$db->selectrow_array('SELECT COUNT(*) FROM academy_accounts');
        my $learners=$db->selectall_arrayref(q{SELECT a.id,d.status FROM academy_accounts a
          JOIN academy_account_roles r ON r.account_id=a.id AND r.role='learner' AND r.status='active'
          JOIN academy_learners l ON l.id=a.id LEFT JOIN academy_independent_admission d ON d.learner_id=a.id
          WHERE a.active=1 AND a.identity_verified=1},{Slice=>{}});
        my $active=0;
        for my $l (@$learners) {
            if (learner_admitted($db,$l->{id})) {$active++}
        }
        my ($pending)=$db->selectrow_array(q{SELECT COUNT(*) FROM academy_accounts a
          JOIN academy_account_roles r ON r.account_id=a.id AND r.role='professor' AND r.status='pending'
          JOIN academy_professor_verifications v ON v.professor_id=a.id AND v.status='pending'});
        my ($professors)=$db->selectrow_array(q{SELECT COUNT(*) FROM academy_accounts a
          JOIN academy_account_roles r ON r.account_id=a.id AND r.role='professor' AND r.status='active'
          JOIN academy_professor_verifications v ON v.professor_id=a.id AND v.status='verified'
          WHERE a.active=1 AND a.identity_verified=1});
        return {total_accounts=>0+$total,pending_approvals=>0+$pending,active_learners=>$active,verified_professors=>0+$professors};
    });
}
sub list {
    my ($self,%args)=@_;
    croak 'invalid request' if grep {$_ ne 'administrator_id' && $_ ne 'kind' && $_ ne 'after_id'} keys %args;
    my $admin=valid_id($args{administrator_id});
    my $kind=$args{kind};
    croak 'invalid inventory' unless defined($kind) && !ref($kind) && exists $queries{$kind};
    my $after=$args{after_id} // 0;
    croak 'invalid cursor' unless !ref($after) && $after =~ /\A(?:0|[1-9][0-9]{0,17})\z/;
    return $self->_transaction(sub {
        require_active_role($self->{dbh},$admin,'administrator');
        require_ceo_admin($self->{dbh},$admin,$self->{ceo_account_id}) if $kind eq 'study_times';
        if ($kind eq 'questions' && (!defined($self->{ceo_account_id}) || $admin ne $self->{ceo_account_id})) {
            return $self->{dbh}->selectall_arrayref(q{SELECT q.id,q.lesson_id,q.approved,q.revision,q.prompt_bs,q.prompt_en,
              q.choice1_bs,q.choice1_en,q.choice2_bs,q.choice2_en,q.choice3_bs,q.choice3_en,q.choice4_bs,q.choice4_en,q.correct_choice
              FROM assessment_questions q WHERE q.id>? AND }.ordinary_draft_clause().q{ ORDER BY q.id LIMIT ?},{Slice=>{}},$after,$admin,50);
        }
        if ($kind eq 'materials') {
            my ($encoding)=$self->{dbh}->selectrow_array('PRAGMA encoding');
            croak 'unsupported SQLite text encoding' unless defined($encoding) && $encoding =~ /\A(?:UTF-8|UTF-16le|UTF-16be)\z/;
            my $rows=$self->{dbh}->selectall_arrayref($queries{$kind},{Slice=>{}},$after,50);
            for my $row (@$rows) {
                my $unavailable=0;
                for my $field (qw(title_bs title_en body_bs body_en)) {
                    my ($ok,$value)=Academy::SQLiteCompat::decode_database_blob(delete($row->{"raw_$field"}),$encoding);
                    $unavailable=1 unless $ok;
                    $row->{$field}=$ok ? $value : undef if $field =~ /\Atitle_/;
                }
                $row->{unavailable}=1 if $unavailable;
            }
            return $rows;
        }
        return $self->{dbh}->selectall_arrayref($queries{$kind},{Slice=>{}},$after,50);
    });
}
1;
