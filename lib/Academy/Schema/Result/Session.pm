package Academy::Schema::Result::Session;
use strict;
use warnings;
use base 'DBIx::Class::Core';
__PACKAGE__->table('academy_dancer_sessions');
__PACKAGE__->add_columns(
    sessions_id => {data_type=>'text'},
    session_data => {data_type=>'text'},
);
__PACKAGE__->set_primary_key('sessions_id');
1;
