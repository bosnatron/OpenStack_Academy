use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::Migrations;
use Academy::RegistrationFlow;
{
    package FictionalDelivery;
    sub new {bless {messages=>[],fail=>0},shift}
    sub send_challenge {
        my ($self,%args)=@_;push @{$self->{messages}},\%args;
        die 'fictional delivery unavailable' if $self->{fail} && $self->{fail} eq 'throw';
        return 0 if $self->{fail} && $self->{fail} eq 'false';
        return 1;
    }
}
my $dir=tempdir(CLEANUP=>1);my $path="$dir/flow.sqlite";
Academy::Migrations->apply(database_path=>$path,migration_dir=>'migrations');
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
my $delivery=FictionalDelivery->new;
ok(!eval {Academy::RegistrationFlow->new(dbh=>$db,delivery=>$delivery,code_ttl=>300);1},'delivery failure reporter must be configured');
my @failures;
my $flow=Academy::RegistrationFlow->new(dbh=>$db,delivery=>$delivery,code_ttl=>300,on_delivery_failure=>sub {push @failures,[@_]});
my %request=(username=>'fictional',contact_email=>'fictional@example.test',language=>'bs');
$delivery->{fail}='throw';
is($flow->request_registration(%request),1,'delivery failure does not expose account existence');
is_deeply($failures[0],['create_password'],'failure reporting contains no code or contact');
my $first=$delivery->{messages}[0]{token};
is($db->selectrow_array('SELECT COUNT(*) FROM academy_local_identities'),1,'failed delivery leaves one pending account for retry');
$delivery->{fail}=0;
is($flow->request_registration(%request),1,'retry has the same public result');
my $latest=$delivery->{messages}[1]{token};
isnt($latest,$first,'retry issues a fresh code');
ok(!eval {$flow->complete(token=>$first,new_password=>'fictional-password');1},'older code cannot complete registration');
ok($flow->complete(token=>$latest,new_password=>'fictional-password'),'latest code completes registration');
my $sent=@{$delivery->{messages}};
is($flow->request_registration(%request),1,'existing verified account receives same public result');
is(scalar @{$delivery->{messages}},$sent,'existing verified account is not re-registered');
is($flow->request_registration(%request,contact_email=>'other@example.test'),1,'conflicting registration receives same public result');
is(scalar @{$delivery->{messages}},$sent,'conflicting registration sends no code');
is($flow->request_reset(contact_email=>'unknown@example.test',language=>'en'),1,'unknown reset contact receives generic result');
is($flow->request_reset(contact_email=>'fictional@example.test',language=>'en'),1,'known reset contact receives the same generic result');
is($delivery->{messages}[-1]{purpose},'reset_password','only eligible contact receives a reset code');
ok($flow->complete(token=>$delivery->{messages}[-1]{token},new_password=>'replacement-password'),'reset code is accepted');
$delivery->{fail}='false';
is($flow->request_reset(contact_email=>'fictional@example.test',language=>'bs'),1,'false delivery return preserves the generic public result');
is_deeply($failures[-1],['reset_password'],'false delivery return is reported without sensitive values');
$db->disconnect;
done_testing;
