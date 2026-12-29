package Academy::DatabaseBinding;
use strict;
use warnings;
use Carp qw(croak);

# Require all trusted adapters to use the same persistent SQLite database.
# Comparing SQLite's reported main-file path also rejects in-memory databases.
sub require_same {
    my ($class,@handles)=@_;
    croak 'database handles required' unless @handles >= 2;
    my $expected;
    for my $dbh (@handles) {
        croak 'SQLite database required' unless $dbh && ($dbh->{Driver}{Name} // '') eq 'SQLite';
        croak 'foreign keys required' unless $dbh->selectrow_array('PRAGMA foreign_keys');
        my ($file)=map {$_->[2]} grep {$_->[1] eq 'main'} @{$dbh->selectall_arrayref('PRAGMA database_list')};
        croak 'persistent database required' unless defined($file) && length($file);
        $expected=$file unless defined $expected;
        croak 'database mismatch' unless $file eq $expected;
    }
    return 1;
}
1;
