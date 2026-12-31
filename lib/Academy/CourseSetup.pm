package Academy::CourseSetup;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_active_role);
use Academy::AchievementCatalog;

# The positions follow the existing Academy lesson list, including the tmux
# and Lynx placeholders. No lesson text, questions or approvals are created.
sub initialize {
    my ($self,%args)=@_;my $admin=valid_id($args{administrator_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $rows=$dbh->selectall_arrayref('SELECT id,position,next_lesson_id FROM academy_lessons ORDER BY position',{Slice=>{}});
        if (@$rows) {
            croak 'existing course requires review' unless @$rows==11;
            for my $i (0..10) {
                croak 'existing course requires review' unless $rows->[$i]{position}==$i+1;
                my $next=$rows->[$i]{next_lesson_id};
                croak 'existing course requires review' if $i<10 && (!defined($next) || $next!=$rows->[$i+1]{id});
                croak 'existing course requires review' if $i==10 && defined($next);
            }
            return 0;
        }
        my @ids;
        for my $position (1..11) {
            $dbh->do('INSERT INTO academy_lessons(position,student_available,assessment_enabled) VALUES(?,?,0)',undef,$position,$position==1 ? 1 : 0);
            push @ids,$dbh->sqlite_last_insert_rowid;
        }
        for my $i (0..9) {$dbh->do('UPDATE academy_lessons SET next_lesson_id=? WHERE id=?',undef,$ids[$i+1],$ids[$i])}
        my $competencies=Academy::AchievementCatalog->competencies;
        croak 'competency catalog mismatch' unless @$competencies==@ids;
        for my $i (0..$#ids) {$dbh->do('INSERT INTO academy_competency_bindings(competency_id,lesson_id) VALUES(?,?)',undef,$competencies->[$i]{id},$ids[$i])}
        $dbh->do(q{INSERT INTO academy_course_audit(actor_id,action) VALUES(?,'initialize')},undef,$admin);
        return scalar @ids;
    });
}
1;
