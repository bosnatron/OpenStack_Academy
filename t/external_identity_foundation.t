use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use OIDC::Client::Identity;
use Academy::Migrations;
use Academy::ExternalIdentity;
my $dir=tempdir(CLEANUP=>1);my $path="$dir/external.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
$db->do('INSERT INTO academy_accounts(id,identity_verified) VALUES(1,1)');
$db->do(q{INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(1,'local','same@example.test','fixture')});
my $issuer='https://identity.example.test';
my $external=Academy::ExternalIdentity->new(dbh=>$db,issuer=>$issuer,clock=>sub {1000});
sub identity {
    my (%args)=@_;my $sub=$args{subject}//'fictional-subject';my $iss=$args{issuer}//$issuer;my $exp=$args{exp}//1200;
    return OIDC::Client::Identity->new(subject=>$sub,claims=>{iss=>$iss,sub=>$args{claim_sub}//$sub,exp=>$exp,email=>'same@example.test'},token=>'fictional-token',expires_at=>$exp);
}
sub denied (&$) {my($f,$msg)=@_;my $ok=eval {$f->();1};ok(!$ok,$msg)}
my $first=$external->authenticate(identity=>identity());
ok($first->{account_id} != 1,'matching email does not link to an existing local account');
is($external->authenticate(identity=>identity())->{account_id},$first->{account_id},'same issuer and subject returns the same learner');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_account_roles WHERE account_id=? AND role=?',undef,$first->{account_id},'learner'),1,'new external identity receives learner role');
is($db->selectrow_array('SELECT COUNT(*) FROM academy_account_roles WHERE account_id=? AND role IN (?,?)',undef,$first->{account_id},'professor','administrator'),0,'identity claims do not grant professor or administrator roles');
my $other=Academy::ExternalIdentity->new(dbh=>$db,issuer=>'https://other.example.test',clock=>sub{1000});
my $other_ctx=$other->authenticate(identity=>identity(issuer=>'https://other.example.test'));
isnt($other_ctx->{account_id},$first->{account_id},'same subject under a different issuer is a different account');
denied {$external->authenticate(identity=>identity(issuer=>'https://wrong.example.test'))} 'wrong issuer rejected';
denied {$external->authenticate(identity=>identity(claim_sub=>'another-subject'))} 'subject mismatch rejected';
denied {$external->authenticate(identity=>identity(exp=>1000))} 'expired identity rejected at boundary';
denied {$external->authenticate(identity=>{subject=>'fictional-subject'})} 'raw request hash cannot stand in for an OIDC identity object';
$db->do('UPDATE academy_accounts SET active=0 WHERE id=?',undef,$first->{account_id});
denied {$external->authenticate(identity=>identity())} 'disabled external account cannot sign in';
is($db->selectrow_array('SELECT COUNT(*) FROM academy_external_identities'),2,'disabled account does not silently get recreated');
$db->disconnect;
done_testing;
