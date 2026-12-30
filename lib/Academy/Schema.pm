package Academy::Schema;
use strict;
use warnings;
use base 'DBIx::Class::Schema';
use Carp qw(croak);
use Academy::SQLiteCompat ();
__PACKAGE__->load_namespaces;

# DBIC sessions may be opened in a new process without an Academy::Storage
# object. Configure strict text decoding on every schema connection too.
sub connection {
    my ($self,@info)=@_;
    my $schema=$self->SUPER::connection(@info);
    return $schema unless @info;
    my $dbh=$schema->storage->dbh;
    croak 'SQLite database required' unless ($dbh->{Driver}{Name} // '') eq 'SQLite';
    Academy::SQLiteCompat::configure($dbh);
    return $schema;
}
1;
