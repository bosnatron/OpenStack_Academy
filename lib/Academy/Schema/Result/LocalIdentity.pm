package Academy::Schema::Result::LocalIdentity;
use strict;
use warnings;
use base 'DBIx::Class::Core';
use Academy::Password qw(verify_password);
__PACKAGE__->table('academy_local_identities');
__PACKAGE__->add_columns(
    account_id => { data_type => 'integer' },
    username => { data_type => 'text' },
    contact_email => { data_type => 'text' },
    password_hash => { data_type => 'text', is_nullable => 1 },
    enabled => { data_type => 'integer' },
);
__PACKAGE__->set_primary_key('account_id');
__PACKAGE__->belongs_to(account => 'Academy::Schema::Result::Account', 'account_id');

# Auth::Extensible's DBIC provider can invoke this method by configuring
# users_password_check. Authentication endpoints are deliberately not wired up.
sub check_password {
    my ($self, $plaintext) = @_;
    my $schema = $self->result_source->schema;
    my $current = $schema->resultset('LocalIdentity')->find($self->account_id);
    return 0 unless $current && $current->enabled;
    my $account = $schema->resultset('Account')->find($current->account_id);
    return 0 unless $account && $account->active && $account->identity_verified;
    return verify_password($current->password_hash, $plaintext);
}
1;
