use strict;
use warnings;
use YAML ();
my $base = $ENV{ACADEMY_HOME} // die "ACADEMY_HOME is required\n";
my $repo = $ENV{ACADEMY_REPO} // die "ACADEMY_REPO is required\n";
my $port = $ENV{ACADEMY_BROWSER_PORT} // 15470;
die "invalid browser port\n" unless $port =~ /\A[0-9]+\z/ && $port >= 1024 && $port <= 65535;
my $config = {
 appname=>'Web', appdir=>$repo, canonical_site_url=>"http://127.0.0.1:$port",
 log=>'error', layout=>'main', charset=>'UTF-8', template=>'template_toolkit', session=>'DBIC',
 academy_foundation=>{ceo_account_id=>1,session_max_age=>3600,session_idle_timeout=>900,login_account_max=>10,login_source_max=>100,login_window=>60},
 engines=>{template=>{template_toolkit=>{start_tag=>'<%',end_tag=>'%>'}},session=>{DBIC=>{db_connection_name=>'default',is_http_only=>1,cookie_same_site=>'Lax'}}},
 plugins=>{DBIC=>{default=>{dsn=>"dbi:SQLite:dbname=$base/academy.sqlite",schema_class=>'Academy::Schema',options=>{on_connect_do=>['PRAGMA foreign_keys = ON']}}},
  'Auth::Extensible'=>{no_login_handler=>1,no_default_pages=>1,reset_password_handler=>0,uri_base=>"http://127.0.0.1:$port",realms=>{local=>{provider=>'DBIC',schema_name=>'default',users_resultset=>'LocalIdentity',users_username_column=>'username',users_password_column=>'password_hash',users_password_check=>'check_password'}}}}
};
YAML::DumpFile("$base/config.yml", $config);
