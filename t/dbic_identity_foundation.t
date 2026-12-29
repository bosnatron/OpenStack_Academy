use strict;
use warnings;
use Test::More;
use Academy::Schema;
use Academy::Password qw(hash_password);

my $schema = Academy::Schema->connect('dbi:SQLite:dbname=:memory:', '', '', {
    RaiseError => 1, AutoCommit => 1, on_connect_do => ['PRAGMA foreign_keys=ON'],
});
my $dbh = $schema->storage->dbh;
for my $path (qw(migrations/001_assessment_foundation.sql migrations/004_local_identity_foundation.sql)) {
    open my $input, '<', $path or die "$path: $!";
    local $/; my $sql = <$input>; close $input;
    $sql =~ s/^--[^\n]*\n//mg;
    $dbh->do($_) for grep { /\S/ } split /;/, $sql;
}
my $account = $schema->resultset('Account')->create({id=>1,active=>1,identity_verified=>1});
my $identity = $schema->resultset('LocalIdentity')->create({account_id=>1,username=>'fixture',contact_email=>'fixture@example.test',password_hash=>hash_password('fictional-password'),enabled=>1});
ok($identity->check_password('fictional-password'), 'active verified identity and correct password');
ok(!$identity->check_password('wrong'), 'wrong password denied');
$account->update({identity_verified=>0});
ok(!$identity->check_password('fictional-password'), 'unverified account denied');
$account->update({identity_verified=>1,active=>0});
ok(!$identity->check_password('fictional-password'), 'inactive account denied');
$account->update({active=>1});
$schema->resultset('LocalIdentity')->find(1)->update({enabled=>0});
ok(!$identity->check_password('fictional-password'), 'disabled local identity denied');
$schema->resultset('LocalIdentity')->find(1)->update({enabled=>1,password_hash=>hash_password('replacement')});
ok(!$identity->check_password('fictional-password'), 'replaced password rejected on previously loaded object');
ok($identity->check_password('replacement'), 'current password accepted on previously loaded object');
done_testing;
