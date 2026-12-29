package Academy::AdminInventory;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_active_role);

# These are deliberately explicit projections: secrets, authentication
# tokens, verification codes and password hashes are never returned.
my %queries=(
    accounts => q{SELECT a.id,a.active,a.identity_verified,a.auth_generation,i.username,i.contact_email,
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
    results => q{SELECT id,learner_id,lesson_id,class_id,state,invalidated,score,result,started_at,graded_at
      FROM assessment_attempts WHERE id>? ORDER BY id LIMIT ?},
    questions => q{SELECT id,lesson_id,approved,revision,prompt_bs,prompt_en,choice1_bs,choice1_en,choice2_bs,choice2_en,
      choice3_bs,choice3_en,choice4_bs,choice4_en,correct_choice FROM assessment_questions WHERE id>? ORDER BY id LIMIT ?},
    materials => q{SELECT id,lesson_id,kind,status,revision,title_bs,title_en FROM academy_teaching_materials WHERE id>? ORDER BY id LIMIT ?},
);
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
        return $self->{dbh}->selectall_arrayref($queries{$kind},{Slice=>{}},$after,50);
    });
}
1;
