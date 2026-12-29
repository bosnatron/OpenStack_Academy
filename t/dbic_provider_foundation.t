use strict;
use warnings;
use Test::More;
use Plack::Test;
use HTTP::Request::Common;
use FindBin;
BEGIN { $ENV{DANCER_CONFDIR} = "$FindBin::Bin/fixtures/auth-dbic"; }
use Academy::Password qw(hash_password);
use Academy::LocalAuth;
{
    package AcademyAuthFixture;
    use Dancer2;
    use Dancer2::Plugin::DBIC;
    use Dancer2::Plugin::Auth::Extensible;
    my $schema = schema('default');
    my $dbh = $schema->storage->dbh;
    for my $path (qw(migrations/001_assessment_foundation.sql migrations/004_local_identity_foundation.sql)) {
        open my $input, '<', $path or die "$path: $!";
        local $/; my $sql = <$input>; close $input;
        $sql =~ s/^--[^\n]*\n//mg;
        $dbh->do($_) for grep { /\S/ } split /;/, $sql;
    }
    { open my $input, '<', 'migrations/009_session_generation.sql' or die $!; local $/; my $sql=<$input>;close $input;$dbh->{sqlite_allow_multiple_statements}=1;$dbh->do($sql);$dbh->{sqlite_allow_multiple_statements}=0; }
    $schema->resultset('Account')->create({id=>1,active=>1,identity_verified=>1});
    $schema->resultset('LocalIdentity')->create({account_id=>1,username=>'fictional',contact_email=>'fictional@example.test',password_hash=>Academy::Password::hash_password('fixture-password'),enabled=>1});
    sub test_schema { $schema }
    post '/check' => sub {
        my $ok = authenticate_user(body_parameters->get('username'), body_parameters->get('password'), 'local');
        return $ok ? 'allowed' : 'denied';
    };
    post '/guarded-check' => sub {
        my $service=Academy::LocalAuth->new(dbh=>$dbh,clock=>sub{1000},authenticate=>sub {
            my $ok=authenticate_user($_[0],$_[1],'local');
            if (body_parameters->get('simulate_reset')) {
                $dbh->do('UPDATE academy_local_identities SET password_hash=? WHERE account_id=1',undef,Academy::Password::hash_password('new-fixture-password'));
            }
            return $ok;
        });
        my $context=$service->authenticate(username=>body_parameters->get('username'),password=>body_parameters->get('password'));
        return $context ? 'allowed' : 'denied';
    };
}
my $app = AcademyAuthFixture->to_app;
test_psgi app => $app, client => sub {
    my ($cb) = @_;
    is($cb->(POST '/check', [username=>'fictional',password=>'fixture-password'])->content, 'allowed', 'real plugin and DBIC provider accept valid fixture');
    is($cb->(POST '/check', [username=>'fictional',password=>'incorrect'])->content, 'denied', 'real plugin rejects wrong password');
    is($cb->(POST '/check', [username=>'missing',password=>'fixture-password'])->content, 'denied', 'real plugin rejects unknown user');
    AcademyAuthFixture::test_schema()->resultset('Account')->find(1)->update({identity_verified=>0});
    is($cb->(POST '/check', [username=>'fictional',password=>'fixture-password'])->content, 'denied', 'real plugin rejects unverified account');
    AcademyAuthFixture::test_schema()->resultset('Account')->find(1)->update({identity_verified=>1,active=>0});
    is($cb->(POST '/check', [username=>'fictional',password=>'fixture-password'])->content, 'denied', 'real plugin rejects inactive account');
    AcademyAuthFixture::test_schema()->resultset('Account')->find(1)->update({active=>1});
    AcademyAuthFixture::test_schema()->resultset('LocalIdentity')->find(1)->update({enabled=>0});
    is($cb->(POST '/check', [username=>'fictional',password=>'fixture-password'])->content, 'denied', 'real plugin rejects disabled local identity');
    AcademyAuthFixture::test_schema()->resultset('LocalIdentity')->find(1)->update({enabled=>1});
    is($cb->(POST '/guarded-check', [username=>'fictional',password=>'fixture-password'])->content, 'allowed', 'local auth adapter uses the real plugin successfully');
    is($cb->(POST '/guarded-check', [username=>'fictional',password=>'fixture-password',simulate_reset=>1])->content, 'denied', 'real plugin match is rejected when reset occurs before authentication completes');
    is($cb->(POST '/guarded-check', [username=>'fictional',password=>'new-fixture-password'])->content, 'allowed', 'new credential works after the simulated reset');
};
done_testing;
