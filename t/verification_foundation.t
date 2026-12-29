use strict;
use warnings;
use Test::More;
use DBI;
use Academy::Verification;
use Academy::Password qw(verify_password);

# Internal workflow only: no delivery adapter, HTTP endpoint or session.
my $db=DBI->connect('dbi:SQLite:dbname=:memory:','','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
$db->do('PRAGMA foreign_keys=ON');
for my $file (qw(migrations/001_assessment_foundation.sql migrations/004_local_identity_foundation.sql migrations/005_verification_foundation.sql)) {
    open my $fh,'<',$file or die "$file: $!"; local $/; my $sql=<$fh>; close $fh;
    $sql =~ s/^--[^\n]*\n//mg; $db->do($_) for grep {/\S/} split /;/,$sql;
}
{ open my $fh,'<','migrations/007_contact_change_invalidation.sql' or die $!; local $/; my $sql=<$fh>; close $fh; $db->do($sql); }
{ open my $fh,'<','migrations/008_account_state_invalidation.sql' or die $!; local $/; my $sql=<$fh>; close $fh; $db->{sqlite_allow_multiple_statements}=1; $db->do($sql); $db->{sqlite_allow_multiple_statements}=0; }
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,0),(2,0)');
$db->do(q{INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(1,'fictional-one','one@example.test',NULL),(2,'fictional-two','two@example.test',NULL)});
my $v=Academy::Verification->new(dbh=>$db);
sub denied (&$) {my($f,$msg)=@_; my $ok=eval {$f->();1};ok(!$ok,$msg)}
my $old=$v->issue(account_id=>1,purpose=>'create_password',expires_at=>time+300);
my $token=$v->issue(account_id=>1,purpose=>'create_password',expires_at=>time+300);
is(length($token),64,'issued token is 32 random bytes encoded as hex');
isnt($token,$old,'reissue generates a distinct token');
isnt($db->selectrow_array('SELECT token_digest FROM academy_verification_challenges WHERE state=?',undef,'open'),$token,'stores a digest rather than the bearer token');
denied { $v->consume_and_set_password(token=>$old,new_password=>'fictional-password') } 'superseded challenge is rejected';
is($db->selectrow_array('SELECT identity_verified FROM academy_accounts WHERE id=1'),0,'failed proof does not verify identity');
ok($v->consume_and_set_password(token=>$token,new_password=>'fictional-password'),'valid proof permits first password creation');
is($db->selectrow_array('SELECT identity_verified FROM academy_accounts WHERE id=1'),1,'identity verification is recorded');
ok(verify_password($db->selectrow_array('SELECT password_hash FROM academy_local_identities WHERE account_id=1'),'fictional-password'),'new password uses the Argon2id verifier');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_account_roles WHERE account_id=1'),0,'verification does not grant a role');
denied { $v->consume_and_set_password(token=>$token,new_password=>'another-password') } 'consumed proof cannot be reused';
denied { $v->issue(account_id=>1,purpose=>'create_password',expires_at=>time+300) } 'already verified identity cannot create a second first password';
denied { $v->issue(account_id=>2,purpose=>'reset_password',expires_at=>time+300) } 'unverified account cannot use reset';
denied { $v->issue(account_id=>1,purpose=>'reset_password',expires_at=>1) } 'already-expired challenge cannot be issued';
my $reset=$v->issue(account_id=>1,purpose=>'reset_password',expires_at=>time+300);
denied { $v->consume_and_set_password(token=>$reset,new_password=>'') } 'invalid new password does not consume proof';
is($db->selectrow_array('SELECT state FROM academy_verification_challenges WHERE token_digest=?',undef,Digest::SHA::sha256_hex($reset)),'open','invalid password leaves challenge open');
ok($v->consume_and_set_password(token=>$reset,new_password=>'replacement-password'),'valid reset succeeds');
ok(!verify_password($db->selectrow_array('SELECT password_hash FROM academy_local_identities WHERE account_id=1'),'fictional-password'),'previous password no longer verifies');
ok(verify_password($db->selectrow_array('SELECT password_hash FROM academy_local_identities WHERE account_id=1'),'replacement-password'),'replacement password verifies');
my $disabled=$v->issue(account_id=>1,purpose=>'reset_password',expires_at=>time+300);
$db->do(q{UPDATE academy_local_identities SET contact_email='changed@example.test' WHERE account_id=1});
denied { $v->consume_and_set_password(token=>$disabled,new_password=>'other-password') } 'proof issued for a previous email cannot be used';
$db->do(q{UPDATE academy_local_identities SET contact_email='one@example.test' WHERE account_id=1});
denied { $v->consume_and_set_password(token=>$disabled,new_password=>'other-password') } 'restoring the previous email cannot revive old proof';
$disabled=$v->issue(account_id=>1,purpose=>'reset_password',expires_at=>time+300);
$db->do('UPDATE academy_accounts SET active=0 WHERE id=1');
denied { $v->consume_and_set_password(token=>$disabled,new_password=>'other-password') } 'disabled account cannot consume an existing proof';
$db->do('UPDATE academy_accounts SET active=1 WHERE id=1');
denied { $v->consume_and_set_password(token=>$disabled,new_password=>'other-password') } 'reactivating an account cannot revive old proof';
$disabled=$v->issue(account_id=>1,purpose=>'reset_password',expires_at=>time+300);
$db->do('UPDATE academy_local_identities SET enabled=0 WHERE account_id=1');
$db->do('UPDATE academy_local_identities SET enabled=1 WHERE account_id=1');
denied { $v->consume_and_set_password(token=>$disabled,new_password=>'other-password') } 'reenabling a local identity cannot revive old proof';
$disabled=$v->issue(account_id=>1,purpose=>'reset_password',expires_at=>time+300);
$db->do('UPDATE academy_verification_challenges SET expires_at=1 WHERE token_digest=?',undef,Digest::SHA::sha256_hex($disabled));
denied { $v->consume_and_set_password(token=>$disabled,new_password=>'other-password') } 'expired proof cannot reset password';
my $before=$db->selectrow_array('SELECT COUNT(*) FROM academy_accounts');
denied { $v->register_learner(username=>'three',contact_email=>'not-an-email',expires_at=>time+300) } 'invalid registration email is rejected';
denied { $v->register_learner(username=>'three',contact_email=>'one@example.test',expires_at=>time+300) } 'duplicate contact address is rejected';
denied { $v->register_learner(username=>'three',contact_email=>'three@example.test',expires_at=>1) } 'expired registration cannot be created';
is($db->selectrow_array('SELECT COUNT(*) FROM academy_accounts'),$before,'failed registration rolls back account creation');
my $pending=$v->register_learner(username=>'three',contact_email=>'three@example.test',expires_at=>time+300);
is($pending->{delivery_email},'three@example.test','fixture returns the intended delivery address to the trusted adapter');
is($db->selectrow_array('SELECT identity_verified FROM academy_accounts WHERE id=?',undef,$pending->{account_id}),0,'registered learner starts unverified');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_account_roles WHERE account_id=? AND role=? AND status=?',undef,$pending->{account_id},'learner','active'),1,'learner role is assigned separately from proof');
ok($v->consume_and_set_password(token=>$pending->{verification_token},new_password=>'fictional-register-password'),'fixture-delivered proof completes registration');
is($db->selectrow_array('SELECT identity_verified FROM academy_accounts WHERE id=?',undef,$pending->{account_id}),1,'registration proof verifies identity');
done_testing;
