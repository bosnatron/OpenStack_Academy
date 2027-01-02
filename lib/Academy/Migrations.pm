package Academy::Migrations;
use strict;
use warnings;
use Carp qw(croak);
use DBI;
use Digest::SHA qw(sha256_hex);
use File::Spec ();
my @EXPECTED = qw(
    001_assessment_foundation.sql
    002_school_foundation.sql
    003_governance_foundation.sql
    004_local_identity_foundation.sql
    005_verification_foundation.sql
    006_content_audit_foundation.sql
    007_contact_change_invalidation.sql
    008_account_state_invalidation.sql
    009_session_generation.sql
    010_server_session_registry.sql
    011_dancer_sessions.sql
    012_external_identities.sql
    013_auth_rate_limits.sql
    014_teaching_materials.sql
    015_course_setup_audit.sql
    016_lesson_timing_audit.sql
    017_assessment_state_audit.sql
    018_question_revision_audit.sql
    019_admin_school_audit.sql
    020_class_revision.sql
    021_assessment_revision.sql
    022_admin_class_edit_audit.sql
    023_admin_class_audit_values.sql
    024_lesson_timing_revision.sql
    025_independent_admission.sql
    026_study_time_registration.sql
    027_competency_bindings.sql
    028_curriculum_order.sql
    029_first_login_wisdom.sql
    030_automatic_study_time.sql
);

# Administrative setup only. Neither this database path nor this directory may
# come from a web request. Uses a dedicated handle; multiple statements are
# never enabled on the application connection.
sub apply {
    my ($class,%args)=@_;
    my $path=$args{database_path}; my $dir=$args{migration_dir};
    croak 'database path required' unless defined($path) && !ref($path) && length($path) && $path !~ /[\x00\r\n]/;
    croak 'migration directory required' unless defined($dir) && !ref($dir) && -d $dir;
    opendir my $dh,$dir or croak 'cannot open migration directory';
    my @names=sort grep {/\A[0-9]{3}_[a-z0-9_]+\.sql\z/ && -f File::Spec->catfile($dir,$_)} readdir $dh;
    closedir $dh;
    croak 'missing or unexpected migration' unless @names == @EXPECTED;
    my @files;
    for my $i (0..$#names) {
        croak 'missing or unexpected migration' unless $names[$i] eq $EXPECTED[$i];
        open my $fh,'<:raw',File::Spec->catfile($dir,$names[$i]) or croak 'cannot read migration';
        local $/;my $sql=<$fh>;close $fh;
        croak 'empty migration' unless defined($sql) && $sql =~ /\S/;
        push @files,{name=>$names[$i],sql=>$sql,sha=>sha256_hex($sql)};
    }
    my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{
        RaiseError=>1,PrintError=>0,AutoCommit=>1,sqlite_allow_multiple_statements=>1,
    }) or croak 'cannot open migration database';
    $db->do('PRAGMA foreign_keys=ON');
    $db->do('BEGIN IMMEDIATE');
    my ($count,$error);
    eval {
        $db->do(q{CREATE TABLE IF NOT EXISTS academy_schema_migrations (name TEXT PRIMARY KEY, sha256 TEXT NOT NULL)});
        my $stored=$db->selectall_arrayref('SELECT name,sha256 FROM academy_schema_migrations',{Slice=>{}});
        my %known=map {$_->{name}=>$_->{sha}} @files;
        for my $row (@$stored) {
            croak 'applied migration missing or modified' unless exists($known{$row->{name}}) && $known{$row->{name}} eq $row->{sha256};
        }
        my %applied=map {$_->{name}=>1} @$stored;
        my $missing=0;
        for my $f (@files) {
            $missing=1 unless $applied{$f->{name}};
            croak 'noncontiguous migration history' if $missing && $applied{$f->{name}};
        }
        $count=0;
        for my $f (@files) {
            next if $applied{$f->{name}};
            # Older databases with lessons but no semantic bindings cannot be
            # safely classified by their positions. Refuse the historical
            # positional inference instead of attaching records to guesses.
            if ($f->{name} eq '027_competency_bindings.sql'
                && $db->selectrow_array('SELECT COUNT(*) FROM academy_lessons')) {
                croak 'existing course lacks verified competency bindings; review required';
            }
            $db->do($f->{sql});
            $db->do('INSERT INTO academy_schema_migrations(name,sha256) VALUES(?,?)',undef,$f->{name},$f->{sha});
            ++$count;
        }
        $db->do('COMMIT'); 1;
    } or do { $error=$@ || 'migration failed';eval {$db->do('ROLLBACK')}; };
    $db->disconnect;
    die $error if $error;
    return $count;
}
1;
