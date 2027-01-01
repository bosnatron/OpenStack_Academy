#!/usr/bin/env perl
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Fcntl qw(:DEFAULT :flock);
use File::Spec;
use Cwd qw(abs_path getcwd);
use IO::Socket::INET;
use IO::Socket::SSL ();
use MIME::Base64 qw(decode_base64);
use Crypt::URandom qw(urandom);
use DBI;
use DBD::SQLite;
use YAML ();
use Academy::Migrations;
use Academy::Verification;
use Academy::Password qw(hash_password validate_new_password);
use Academy::Storage;
use Academy::Governance;
use Academy::BootstrapAdmin;
use Academy::EmailAddress qw(valid_email);

# Local test profile: codes are delivered only to a private local mailbox.
# This does not establish control of an email address and is not production.
umask 077;
my $home=$ENV{HOME} // die "HOME is required\n";
my $repo=abs_path("$FindBin::Bin/..") // die "Repository missing\n";
my $base=$ENV{ACADEMY_LOCAL_HOME} // "$home/Library/Application Support/PerlAcademy-local";
die "Local path must be absolute and must not contain a semicolon or newline\n" if !File::Spec->file_name_is_absolute($base) || $base =~ /[;\x00\r\n]/;
my $command=shift(@ARGV) // '';
die "Use: perl tools/academy-local.pl init|start|code|test-accounts\n" if @ARGV || $command !~ /\A(?:init|start|code|test-accounts)\z/;
sub random_hex { return unpack('H*',urandom(32)) }
sub create_file {
 my ($path,$value)=@_;
 sysopen(my $f,$path,O_WRONLY|O_CREAT|O_EXCL,0600) or die "Cannot create $path: $!\n";
 print {$f} $value or die "Cannot write $path: $!\n";close($f) or die "Cannot close $path: $!\n";
}
sub check_private {
 my ($path)=@_;die "Private file unavailable: $path\n" if -l $path || !-f $path;
 my @s=stat($path);die "Private file permissions invalid: $path\n" unless @s && $s[4]==$> && !($s[2]&0077);
}
sub read_private {
 my ($path)=@_;check_private($path);
 open my $f,'<',$path or die "Cannot read $path: $!\n";local $/;my $v=<$f>;close $f;return $v;
}
sub check_base {
 die "Local setup not found: $base\n" if -l $base || !-d $base;
 my @s=stat($base);die "Local setup directory must be private and owned by you\n" unless @s && $s[4]==$> && !($s[2]&0077);
 $base=abs_path($base) // die "Cannot resolve local directory\n";
}
sub prompt {
 my ($label)=@_;print $label;my $v=<STDIN>;defined $v or die "Input unavailable\n";chomp $v;$v =~ s/\r\z//;return $v;
}
sub secret_prompt {
 my ($label)=@_;die "A terminal is required for password entry\n" unless -t STDIN;
 print $label;system('stty','-echo')==0 or die "Cannot hide password\n";
 my $value;my $ok=eval { local $SIG{INT}=sub {die "Interrupted\n"};local $SIG{TERM}=sub {die "Interrupted\n"};$value=<STDIN>;1 };
 my $err=$@;system('stty','echo');print "\n";die $err unless $ok;defined $value or die "Input unavailable\n";
 chomp $value;$value =~ s/\r\z//;return $value;
}
if ($command eq 'init') {
 die "Refusing to overwrite existing local setup: $base\n" if -e $base || -l $base;
 print "Using Perl $^V; DBI $DBI::VERSION; DBD::SQLite $DBD::SQLite::VERSION\n";
 my @required=qw(Dancer2 Dancer2::Plugin::DBIC Dancer2::Plugin::Auth::Extensible Dancer2::Plugin::Auth::Extensible::Provider::DBIC Dancer2::Session::DBIC DBIx::Class Crypt::Argon2 Email::Address::XS Email::MIME Email::Sender::Simple Email::Sender::Transport::SMTP Authen::SASL Plack::Middleware::XSRFBlock HTTP::Server::PSGI Chess::Rep PDF::API2 Text::CSV_XS);
 my @missing;for my $module (@required) {eval "require $module; 1" or push @missing,$module}
 die "Required existing Perl modules unavailable: @missing\n" if @missing;
 DBI->VERSION('1.643');DBD::SQLite->VERSION('1.64');
 die "Existing plackup unavailable: $home/perl5/bin/plackup\n" unless -f "$home/perl5/bin/plackup";
 die "OpenSSL unavailable\n" unless -x '/usr/bin/openssl';
 print "Local test profile only: no email is sent or independently verified.\n";
 my $user=prompt('CEO local username: ');my $email=prompt('CEO local contact email (not verified or emailed): ');
 die "Valid contact email required\n" unless valid_email($email);
 Academy::Verification->validate_registration(username=>$user,contact_email=>$email);
 my $password=secret_prompt('CEO password (15+ characters): ');my $again=secret_prompt('Repeat CEO password: ');
 die "Passwords do not match\n" unless $password eq $again;validate_new_password($password);
 mkdir($base,0700) or die "Cannot create private directory $base: $!\n";check_base();
 mkdir("$base/inbox",0700) or die "Cannot create private inbox: $!\n";
 my $dbpath="$base/academy.sqlite";
 my $n=Academy::Migrations->apply(database_path=>$dbpath,migration_dir=>"$repo/migrations");
 my $db=DBI->connect("dbi:SQLite:dbname=$dbpath",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$db->do('PRAGMA foreign_keys=ON');
 my $v=Academy::Verification->new(dbh=>$db);my $pending=$v->register_or_reissue(username=>$user,contact_email=>$email,expires_at=>time+600) or die "Cannot create local account\n";
 $v->consume_and_set_password(token=>$pending->{verification_token},new_password=>$password);
 my $id=$pending->{account_id};undef $password;undef $again;
 Academy::BootstrapAdmin->new(dbh=>$db)->provision_first(account_id=>$id);$db->disconnect;
 create_file("$base/ceo-id","$id\n");
 for my $name (qw(csrf rate smtp)) {create_file("$base/$name.secret",random_hex()."\n")}
 create_file("$base/openssl.cnf","[req]\ndistinguished_name=dn\nx509_extensions=v3_req\nprompt=no\n[dn]\nCN=localhost\n[v3_req]\nsubjectAltName=DNS:localhost\nbasicConstraints=critical,CA:TRUE\n");
 my $openssl='/usr/bin/openssl';die "OpenSSL unavailable\n" unless -x $openssl;
 my $pid=fork();defined $pid or die "Cannot create certificate\n";
 if (!$pid) {open STDOUT,'>',"$base/certificate.log" or die $!;open STDERR,'>&STDOUT' or die $!;exec $openssl,'req','-x509','-newkey','rsa:2048','-nodes','-days','365','-keyout',"$base/localhost.key",'-out',"$base/localhost.crt",'-config',"$base/openssl.cnf",'-extensions','v3_req';die "Cannot launch OpenSSL\n"}
 waitpid($pid,0);die "Could not create local certificate; see certificate.log\n" if $?;
 print "Created private local database and CEO account. Migrations applied: $n.\n";
 print "No email was sent; this local identity is not proof of mailbox ownership.\n";
 exit 0;
}
check_base();
if ($command eq 'code') {
 my $dir="$base/inbox";die "Local inbox unavailable\n" if -l $dir || !-d $dir;
 opendir(my $dh,$dir) or die "Cannot read local inbox\n";my @files=sort grep {/\A[0-9]{10}-[0-9]+-[0-9]+\.txt\z/} readdir($dh);closedir $dh;
 die "No local verification code has been received yet.\n" unless @files;
 print read_private("$dir/$files[-1]");exit 0;
}
if ($command eq 'test-accounts') {
 # This operation is restricted to the owner's default local test profile.
 my $local=abs_path("$home/Library/Application Support/PerlAcademy-local");
 die "Test accounts require the default local test profile\n" unless defined($local) && $base eq $local;
 check_private("$base/academy.sqlite");
 my $ceo=read_private("$base/ceo-id");$ceo =~ s/\s+\z//;
 die "Invalid CEO binding\n" unless $ceo =~ /\A[1-9][0-9]*\z/;
 # Requiring the local profile's existing private files avoids treating an
 # unrelated database as a test profile merely because its path was supplied.
 check_private("$base/$_.secret") for qw(csrf rate smtp);
 check_private("$base/localhost.key");check_private("$base/localhost.crt");
 my @people=(['profesor_demo','profesor-demo@example.test'],['ucenik_demo','ucenik-demo@example.test']);
 my $db=DBI->connect("dbi:SQLite:dbname=$base/academy.sqlite",'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});
 $db->do('PRAGMA foreign_keys=ON');$db->do('PRAGMA busy_timeout=5000');
 my $storage=Academy::Storage->new(dbh=>$db);my $governance=Academy::Governance->new(dbh=>$db);
 my $exists=sub {for my $p (@people) {die "Test username or email already exists; no accounts changed\n" if $db->selectrow_array('SELECT 1 FROM academy_local_identities WHERE username=? OR contact_email=?',undef,@$p)}};
 $exists->();
 print "Local test accounts only. Both will use the same test password.\n";
 my $password=secret_prompt('Test password: ');my $again=secret_prompt('Repeat test password: ');
 die "Passwords do not match\n" unless $password eq $again;
 my @hashes=(hash_password($password),hash_password($password));undef $password;undef $again;
 $storage->_transaction(sub {
  Academy::Storage::require_ceo_admin($db,$ceo,$ceo);$exists->();
  my @ids;
  for my $index (0..$#people) {
   $db->do('INSERT INTO academy_accounts(identity_verified) VALUES(1)');my $id=$db->sqlite_last_insert_rowid;push @ids,$id;
   $db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(?,'learner','active')},undef,$id);
   $db->do('INSERT INTO academy_learners(id) VALUES(?)',undef,$id);
   $db->do('INSERT INTO academy_local_identities(account_id,username,contact_email,password_hash) VALUES(?,?,?,?)',undef,$id,@{$people[$index]},$hashes[$index]);
  }
  $db->do(q{INSERT INTO academy_account_roles(account_id,role,status) VALUES(?,'professor','pending')},undef,$ids[0]);
  $governance->set_professor_verification(administrator_id=>$ceo,professor_id=>$ids[0],status=>'verified',expected_status=>'pending',expected_generation=>0);
  $governance->set_independent_admission(administrator_id=>$ceo,learner_id=>$ids[1],status=>'approved',expected_revision=>0);
  return 1;
 });
 $db->disconnect;
 print "Created local test logins: profesor_demo and ucenik_demo.\n";
 print "The professor is verified; the student has independent access.\n";
 exit 0;
}
my $ceo=read_private("$base/ceo-id");$ceo =~ s/\s+\z//;die "Invalid CEO binding\n" unless $ceo =~ /\A[1-9][0-9]*\z/;
my %secret=map { my $v=read_private("$base/$_.secret");$v =~ s/\s+\z//;die "Invalid private secret\n" unless $v =~ /\A[0-9a-f]{64}\z/;$_=>$v } qw(csrf rate smtp);
for my $file (qw(academy.sqlite localhost.key localhost.crt)) {check_private("$base/$file")}
sysopen(my $run_lock,"$base/run.lock",O_RDWR|O_CREAT,0600) or die "Cannot open local lock\n";
flock($run_lock,LOCK_EX|LOCK_NB) or die "Local Academy is already running\n";
my $upgraded=Academy::Migrations->apply(database_path=>"$base/academy.sqlite",migration_dir=>"$repo/migrations");
print "Applied $upgraded local database migration(s).\n" if $upgraded;
my $listener=IO::Socket::INET->new(LocalAddr=>'127.0.0.1',LocalPort=>0,Listen=>5,ReuseAddr=>1) or die "Cannot start local test mailbox: $!\n";
my $mail_port=$listener->sockport;
my $config={appname=>'Web',appdir=>$repo,canonical_site_url=>'http://127.0.0.1:5001',log=>'error',layout=>'main',charset=>'UTF-8',template=>'template_toolkit',session=>'DBIC',
 academy_foundation=>{ceo_account_id=>0+$ceo,session_max_age=>3600,session_idle_timeout=>900,login_account_max=>10,login_source_max=>100,login_window=>60,
 registration=>{code_ttl=>600,limits=>{account_max=>10,source_max=>100,window=>60},smtp=>{from=>'academy@example.test',host=>'localhost',port=>$mail_port,security=>'ssl',ca_file=>"$base/localhost.crt",timeout=>10}}},
 engines=>{template=>{template_toolkit=>{start_tag=>'<%',end_tag=>'%>'}},session=>{DBIC=>{db_connection_name=>'default',is_http_only=>1,cookie_same_site=>'Lax'}}},
 plugins=>{DBIC=>{default=>{dsn=>"dbi:SQLite:dbname=$base/academy.sqlite",schema_class=>'Academy::Schema',options=>{on_connect_do=>['PRAGMA foreign_keys = ON']}}},
 'Auth::Extensible'=>{no_login_handler=>1,no_default_pages=>1,reset_password_handler=>0,uri_base=>'http://127.0.0.1:5001',realms=>{local=>{provider=>'DBIC',schema_name=>'default',users_resultset=>'LocalIdentity',users_username_column=>'username',users_password_column=>'password_hash',users_password_check=>'check_password'}}}}};
die "Unsafe existing configuration\n" if -l "$base/config.yml" || (-e "$base/config.yml" && !-f "$base/config.yml");
YAML::DumpFile("$base/config.yml",$config);chmod 0600,"$base/config.yml" or die "Cannot protect config\n";
sub smtp_session {
 my ($plain)=@_;my $socket=IO::Socket::SSL->start_SSL($plain,SSL_server=>1,SSL_cert_file=>"$base/localhost.crt",SSL_key_file=>"$base/localhost.key",SSL_verify_mode=>0) or return;
 $socket->autoflush(1);print {$socket} "220 localhost local test mailbox\r\n";
 my ($authenticated,$recipient,$in_data,$data)=(0,'',0,'');local $SIG{ALRM}=sub {die "mail timeout\n"};alarm 30;
 while (defined(my $line=<$socket>)) {
  die "mail too large\n" if length($line)>8192 || length($data)>131072;
  if ($in_data) {
   if ($line eq ".\r\n" || $line eq ".\n") {
    require Email::MIME;my $mail=Email::MIME->new($data);my $body=$mail->body_str // '';my ($code)=$body =~ /(?<![0-9a-f])([0-9a-f]{64})(?![0-9a-f])/;
    unless (defined $code) {print {$socket} "554 invalid test message\r\n";last}
    my $path=sprintf('%s/inbox/%010d-%d-%d.txt',$base,time,$$,int(rand(1000000000)));
    create_file($path,"Local test recipient: $recipient\nVerification code: $code\n");
    print {$socket} "250 accepted locally\r\n";$in_data=0;$data='';next;
   }
   $line =~ s/\A\.\././;$data.=$line;next;
  }
  if ($line =~ /\AEHLO\b/i) {print {$socket} "250-localhost\r\n250-AUTH PLAIN\r\n250 SIZE 131072\r\n"}
  elsif ($line =~ /\AAUTH PLAIN(?:\s+([^\s]+))?/i) {my $encoded=$1;unless (defined $encoded) {print {$socket} "334 \r\n";$encoded=<$socket>;last unless defined $encoded;$encoded =~ s/\s+\z//}
   if (decode_base64($encoded) eq "\0local\0$secret{smtp}") {$authenticated=1;print {$socket} "235 authenticated\r\n"} else {print {$socket} "535 rejected\r\n";last}}
  elsif (!$authenticated) {print {$socket} "530 authentication required\r\n";last}
  elsif ($line =~ /\AMAIL FROM:/i) {print {$socket} "250 sender accepted\r\n"}
  elsif ($line =~ /\ARCPT TO:\s*<?([^>\s]+)>?/i) {$recipient=$1;if ($recipient =~ /\@example\.test\z/i) {print {$socket} "250 recipient accepted\r\n"} else {print {$socket} "550 local test addresses only\r\n";last}}
  elsif ($line =~ /\ADATA\b/i && length($recipient)) {$in_data=1;print {$socket} "354 send data\r\n"}
  elsif ($line =~ /\AQUIT\b/i) {print {$socket} "221 bye\r\n";last}
  else {print {$socket} "500 unsupported\r\n";last}
 }
 alarm 0;close $socket;
}
my $mail_pid=fork();defined $mail_pid or die "Cannot start local mailbox\n";
if (!$mail_pid) {local $SIG{INT}=sub {exit 0};local $SIG{TERM}=sub {exit 0};$SIG{PIPE}='IGNORE';while (my $socket=$listener->accept()) {eval {smtp_session($socket)};close $socket}exit 0}
close $listener;
$ENV{DANCER_CONFDIR}=$base;$ENV{DANCER_APPHANDLER}='PSGI';$ENV{PERLACADEMY_FOUNDATION_MODE}=1;$ENV{PERLACADEMY_LOCAL_AUTH_MODE}=1;$ENV{PERLACADEMY_REGISTRATION_MODE}=1;
$ENV{PERLACADEMY_CSRF_SECURE}=0;$ENV{PERLACADEMY_CSRF_SECRET}=$secret{csrf};$ENV{PERLACADEMY_RATE_SECRET}=$secret{rate};
$ENV{PERLACADEMY_SMTP_USERNAME}='local';$ENV{PERLACADEMY_SMTP_PASSWORD}=$secret{smtp};
$ENV{ACADEMY_VISITOR_DB}="$base/visitors.sqlite";
my $app_pid=fork();unless (defined $app_pid) {kill 'TERM',$mail_pid;die "Cannot start app\n"}
if (!$app_pid) {my $plack="$home/perl5/bin/plackup";exec $^X,$plack,'-s','HTTP::Server::PSGI','-I',"$repo/lib",'--host','127.0.0.1','--port','5001',"$repo/bin/app.psgi";die "Cannot start plackup\n"}
print "Local test mailbox enabled for example.test addresses only.\nOpen http://127.0.0.1:5001/ — press Control-C to stop.\n";
my $stopping=0;for my $signal (qw(INT TERM)) {$SIG{$signal}=sub {$stopping=1;kill 'TERM',$app_pid,$mail_pid}}
my $first=waitpid(-1,0);my $status=$?;kill 'TERM',$app_pid,$mail_pid;while(waitpid(-1,0)>0) {}
exit($stopping ? 0 : ($status ? 1 : 0));
