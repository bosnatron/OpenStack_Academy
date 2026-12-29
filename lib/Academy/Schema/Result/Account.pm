package Academy::Schema::Result::Account;
use strict;
use warnings;
use base 'DBIx::Class::Core';
__PACKAGE__->table('academy_accounts');
__PACKAGE__->add_columns(
    id => { data_type => 'integer', is_auto_increment => 1 },
    active => { data_type => 'integer' },
    identity_verified => { data_type => 'integer' },
);
__PACKAGE__->set_primary_key('id');
1;
