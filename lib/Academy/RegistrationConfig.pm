package Academy::RegistrationConfig;
use strict;
use warnings;
use Dancer2 appname=>'Web';
use Dancer2::Plugin::DBIC;
use Academy::SMTPDeliveryFactory;
use Academy::RegistrationFlow;
use Academy::RateLimit;
use Academy::RegistrationRoutes;

# This prepares an explicitly configured transport but sends nothing during
# startup. Real provider setup and activation remain separate operator actions.
sub install_from_config {
    my ($class)=@_;
    my $settings=config->{academy_foundation};my $r=ref($settings) eq 'HASH' ? $settings->{registration} : undef;
    die 'registration configuration unavailable' unless ref($r) eq 'HASH' && ref($r->{smtp}) eq 'HASH' && ref($r->{limits}) eq 'HASH';
    my $smtp=$r->{smtp};
    my %registration_keys=map {$_=>1} qw(smtp limits code_ttl);
    my %smtp_keys=map {$_=>1} qw(from host port security ca_file timeout);
    my %limit_keys=map {$_=>1} qw(account_max source_max window);
    die 'registration configuration unavailable' if grep {!$registration_keys{$_}} keys %$r;
    die 'registration configuration unavailable' if grep {!$smtp_keys{$_}} keys %$smtp;
    die 'registration configuration unavailable' if grep {!$limit_keys{$_}} keys %{$r->{limits}};
    my $delivery=Academy::SMTPDeliveryFactory->create(from=>$smtp->{from},host=>$smtp->{host},port=>$smtp->{port},
      security=>$smtp->{security},ca_file=>$smtp->{ca_file},timeout=>$smtp->{timeout},
      username=>$ENV{PERLACADEMY_SMTP_USERNAME},password=>$ENV{PERLACADEMY_SMTP_PASSWORD});
    my $dbh=schema('default')->storage->dbh;
    my $flow=Academy::RegistrationFlow->new(dbh=>$dbh,delivery=>$delivery,code_ttl=>$r->{code_ttl},
      on_delivery_failure=>sub {warn "Verification delivery unavailable\n"});
    my $rate=Academy::RateLimit->new(dbh=>$dbh,secret=>$ENV{PERLACADEMY_RATE_SECRET});
    return Academy::RegistrationRoutes->install(flow=>$flow,rate=>$rate,policy=>$r->{limits});
}
1;
