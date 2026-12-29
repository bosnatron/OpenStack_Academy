package Academy::Schema;
use strict;
use warnings;
use base 'DBIx::Class::Schema';
use Carp qw(croak);
use DBD::SQLite::Constants qw(DBD_SQLITE_STRING_MODE_UNICODE_STRICT);
__PACKAGE__->load_namespaces;

# DBIC sessions may be opened in a new process without an Academy::Storage
# object. Configure strict text decoding on every schema connection too.
sub connection {
    my ($self,@info)=@_;
    my $schema=$self->SUPER::connection(@info);
    return $schema unless @info;
    my $dbh=$schema->storage->dbh;
    croak 'SQLite database required' unless ($dbh->{Driver}{Name} // '') eq 'SQLite';
    $dbh->{sqlite_string_mode}=DBD_SQLITE_STRING_MODE_UNICODE_STRICT;
    return $schema;
}
1;
