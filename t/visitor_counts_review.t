use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use DBI;
use Academy::VisitorActivity;
my $dir=tempdir(CLEANUP=>1);
my $missing="$dir/no.sqlite";
ok(!eval {Academy::VisitorActivity->read_page_view_count($missing);1},'missing visitor source is unavailable');
ok(!-e $missing,'missing visitor source is not created');
my $path="$dir/activity.sqlite";
my $db=DBI->connect("dbi:SQLite:dbname=$path",'','',{RaiseError=>1,PrintError=>0});
Academy::VisitorActivity->new(dbh=>$db);
for my $page (1,1,0) {$db->do(q{INSERT INTO academy_visitor_activity(browser_key,occurred_at,method,path,status,response_ready_ms,is_page) VALUES('fixture',1,'GET','/',200,1,?)},undef,$page)}
$db->disconnect;
my $count=eval {Academy::VisitorActivity->read_page_view_count($path)};
is($count,2,'counts only recorded page views, separately from accounts');
done_testing;
