package Academy::Professor;
use strict;
use warnings;
use Carp qw(croak);
use Academy::SessionGuard;
use Academy::School;
use Academy::ReportExport;
use Academy::TeachingMaterials;
use Academy::Achievements;

# Internal boundary. Session data must be obtained from the server-side engine.
sub new {
    my ($class,%args)=@_;
    return bless {guard=>Academy::SessionGuard->new(%args),school=>Academy::School->new(dbh=>$args{dbh}),export=>Academy::ReportExport->new(font_path=>$args{font_path}),materials=>Academy::TeachingMaterials->new(dbh=>$args{dbh}),achievements=>Academy::Achievements->new(%args),dbh=>$args{dbh}},$class;
}
sub _run {
    my ($self,$method,$args,@allowed)=@_;
    my %allowed=map {$_=>1} ('session',@allowed);
    croak 'invalid request' if grep {!$allowed{$_}} keys %$args;
    my %fields=%$args;delete $fields{session};
    return $self->{guard}->perform(session=>$args->{session},role=>'professor',action=>sub {
        my ($ctx)=@_;
        return {data=>$self->{school}->$method(%fields,professor_id=>$ctx->{account_id}),last_seen=>$ctx->{last_seen}};
    });
}
sub create_class {my ($s,%a)=@_;$s->_run('create_class',\%a,qw(school city grade academic_year language course capacity))}
sub list_classes {my ($s,%a)=@_;$s->_run('list_classes',\%a)}
sub update_class {my ($s,%a)=@_;$s->_run('update_class',\%a,qw(class_id expected_revision school city grade academic_year language course capacity))}
sub issue_invitation {my ($s,%a)=@_;$s->_run('issue_invitation',\%a,qw(class_id expires_at))}
sub list_invitations {my ($s,%a)=@_;$s->_run('list_invitations',\%a,qw(class_id))}
sub revoke_invitation {my ($s,%a)=@_;$s->_run('revoke_invitation',\%a,qw(class_id invitation_id))}
sub remove_member {my ($s,%a)=@_;$s->_run('remove_member',\%a,qw(class_id learner_id))}
sub archive_class {my ($s,%a)=@_;$s->_run('archive_class',\%a,qw(class_id expected_revision))}
sub practical_submissions {
    my ($self,%args)=@_;croak 'invalid request' if grep {$_ ne 'session' && $_ ne 'class_id'} keys %args;
    return $self->{guard}->perform(session=>$args{session},role=>'professor',action=>sub {
        my ($ctx)=@_;return {data=>$self->{achievements}->professor_submissions(professor_id=>$ctx->{account_id},class_id=>$args{class_id}),last_seen=>$ctx->{last_seen}};
    });
}
sub review_practical {
    my ($self,%args)=@_;my %allowed=map {$_=>1} qw(session submission_id expected_revision decision);
    croak 'invalid request' if grep {!$allowed{$_}} keys %args;
    return $self->{guard}->perform(session=>$args{session},role=>'professor',action=>sub {
        my ($ctx)=@_;return {data=>$self->{achievements}->review(professor_id=>$ctx->{account_id},map {$_=>$args{$_}} qw(submission_id expected_revision decision)),last_seen=>$ctx->{last_seen}};
    });
}
sub lessons {
    my ($self,%args)=@_;
    croak 'invalid request' if grep {$_ ne 'session'} keys %args;
    return $self->{guard}->perform(session=>$args{session},role=>'professor',action=>sub {
        my ($ctx)=@_;Academy::School::_professor($self->{dbh},$ctx->{account_id});
        my $rows=$self->{dbh}->selectall_arrayref('SELECT id,position FROM academy_lessons ORDER BY position',{Slice=>{}});
        return {data=>$rows,last_seen=>$ctx->{last_seen}};
    });
}
sub _report {
    my ($self,$professor,$class)=@_;
    my $report=$self->{school}->class_report(class_id=>$class,professor_id=>$professor);
    my $rows=$self->{dbh}->selectall_arrayref(q{SELECT m.learner_id,i.username,a.registered_at FROM academy_class_members m
      JOIN academy_accounts a ON a.id=m.learner_id LEFT JOIN academy_local_identities i ON i.account_id=m.learner_id WHERE m.class_id=?},{Slice=>{}},$class);
    my %names=map {$_->{learner_id}=>$_} @$rows;
    for my $row (@{$report->{members}},@{$report->{results}},@{$report->{study_times}}) {
        my $account=$names{$row->{learner_id}} || {};
        $row->{username}=$account->{username};$row->{registered_at}=$account->{registered_at};
    }
    return $report;
}
sub class_report {
    my ($self,%args)=@_;
    croak 'invalid request' if grep {$_ ne 'session' && $_ ne 'class_id'} keys %args;
    return $self->{guard}->perform(session=>$args{session},role=>'professor',action=>sub {
        my ($ctx)=@_;return {data=>$self->_report($ctx->{account_id},$args{class_id}),last_seen=>$ctx->{last_seen}};
    });
}
sub materials {
    my ($self,%args)=@_;
    my %allowed=map {$_=>1} qw(session lesson_id language);
    croak 'invalid request' if grep {!$allowed{$_}} keys %args;
    return $self->{guard}->perform(session=>$args{session},role=>'professor',action=>sub {
        my ($ctx)=@_;my $unavailable=0;
        my $rows=$self->{materials}->for_professor(professor_id=>$ctx->{account_id},lesson_id=>$args{lesson_id},language=>$args{language},unavailable=>\$unavailable);
        return {data=>$rows,unavailable=>$unavailable?1:0,last_seen=>$ctx->{last_seen}};
    });
}
sub export_report {
    my ($self,%args)=@_;
    my %allowed=map {$_=>1} qw(session class_id format language);
    croak 'invalid request' if grep {!$allowed{$_}} keys %args;
    return $self->{guard}->perform(session=>$args{session},role=>'professor',action=>sub {
        my ($ctx)=@_;
        my $report=$self->_report($ctx->{account_id},$args{class_id});
        return {data=>$self->{export}->render(report=>$report,format=>$args{format},language=>$args{language}),last_seen=>$ctx->{last_seen}};
    });
}
1;
