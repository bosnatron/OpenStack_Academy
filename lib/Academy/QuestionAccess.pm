package Academy::QuestionAccess;
use strict;
use warnings;
use Carp qw(croak);
use Exporter 'import';
our @EXPORT_OK=qw(ordinary_draft_clause require_question_write);

# The question alias is fixed by this module; bind the current administrator ID.
sub _owner_clause {
    return q{EXISTS (SELECT 1 FROM academy_content_audit a
      WHERE a.question_id=q.id AND a.actor_id=? AND a.action='question_create')};
}
sub ordinary_draft_clause {
    return 'q.approved=0 AND '._owner_clause();
}

# Caller holds the same write transaction for authorization and the mutation.
sub require_question_write {
    my ($dbh,$admin,$ceo,$question)=@_;
    return 1 if defined($ceo) && !ref($ceo) && $ceo =~ /\A[1-9][0-9]{0,17}\z/ && $admin eq $ceo;
    my ($allowed)=$dbh->selectrow_array('SELECT 1 FROM assessment_questions q WHERE q.id=? AND '._owner_clause(),undef,$question,$admin);
    croak 'question unavailable or changed' unless $allowed;
    return 1;
}
1;
