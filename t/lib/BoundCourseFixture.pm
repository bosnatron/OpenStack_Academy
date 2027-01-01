package BoundCourseFixture;
use strict;
use warnings;
use DBI;
use Digest::SHA qw(sha256_hex);

# Test-only construction of an explicitly known historical eleven-lesson
# fixture. The production migrator never guesses bindings for a pre-027 DB.
sub prepare {
    my ($class,$path)=@_;
    my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1,sqlite_allow_multiple_statements=>1});
    $db->do('PRAGMA foreign_keys=ON');
    die 'unexpected test course' unless $db->selectrow_array('SELECT COUNT(*) FROM academy_lessons')==1
      && $db->selectrow_array('SELECT COUNT(*) FROM academy_lessons WHERE id=1 AND position=1')==1;
    $db->do('INSERT INTO academy_lessons(id,position) VALUES(?,?)',undef,$_, $_) for 2..11;
    $db->do('UPDATE academy_lessons SET next_lesson_id=? WHERE id=?',undef,$_+1,$_) for 1..10;
    for my $file (sort glob('migrations/0[0-2][0-9]_*.sql')) {
        my ($name)=$file =~ m{([^/]+)$};next if $name =~ /^02[89]_/;
        next if $db->selectrow_array('SELECT 1 FROM academy_schema_migrations WHERE name=?',undef,$name);
        open my $fh,'<:raw',$file or die $!;local $/;my $sql=<$fh>;close $fh;
        $db->do($sql);$db->do('INSERT INTO academy_schema_migrations(name,sha256) VALUES(?,?)',undef,$name,sha256_hex($sql));
    }
    $db->disconnect;
}
1;
