package Academy::AchievementCatalog;
use strict;
use warnings;
use utf8;
use Carp qw(croak);

# These identifiers are permanent competency identities, not lesson positions.
# Changing a lesson's order must never change the meaning of an issued award.
my @COMPETENCIES=(
  {id=>'linux.safe_start',name_bs=>'Siguran početak',name_en=>'Safe Start',criteria_bs=>'Sigurno izaberite disk i prijavite se u instalirani Linux.',criteria_en=>'Select the disk safely and log in to the installed Linux.'},
  {id=>'linux.pathfinder',name_bs=>'Osnove rada u terminalu',name_en=>'Terminal Basics',criteria_bs=>'Koristite putanje, datoteke, dozvole i dokumentaciju za samostalan rad.',criteria_en=>'Use paths, files, permissions and documentation to work independently.'},
  {id=>'vim.text_editor',name_bs=>'Uređivanje teksta',name_en=>'Text Editor',criteria_bs=>'Uredite, sačuvajte i ponovo otvorite tekst koristeći Vim.',criteria_en=>'Edit, save and reopen text using Vim.'},
  {id=>'tmux.session_manager',name_bs=>'Upravljanje sesijama',name_en=>'Session Manager',criteria_bs=>'Pokrenite i ponovo otvorite tmux sesiju te koristite prozore i panele.',criteria_en=>'Start and reattach a tmux session and use windows and panes.'},
  {id=>'lynx.terminal_explorer',name_bs=>'Pregled weba u terminalu',name_en=>'Terminal Web Browsing',criteria_bs=>'Koristite Lynx za pronalaženje stranice, kretanje i siguran izlaz.',criteria_en=>'Use Lynx to find a page, navigate and exit safely.'},
  {id=>'perl.first_programs',name_bs=>'Prvi Perl programi',name_en=>'First Perl Programs',criteria_bs=>'Napišite objašnjene Perl programe koji koriste varijable i čitaju datoteku.',criteria_en=>'Write explained Perl programs that use variables and read a file.'},
  {id=>'cpan.module_explorer',name_bs=>'Istraživač modula',name_en=>'Module Explorer',criteria_bs=>'Pronađite Perl modul, dokumentaciju i način instalacije pomoću CPAN-a.',criteria_en=>'Find a Perl module, its documentation and an installation method using CPAN.'},
  {id=>'git.version_keeper',name_bs=>'Čuvar verzija',name_en=>'Version Keeper',criteria_bs=>'Kreirajte GitHub račun, forkajte zadani repozitorij, klonirajte ga i uspješno povucite izmjene; pokažite rezultat profesoru.',criteria_en=>'Create a GitHub account, fork the designated repository, clone it and successfully pull changes; show the results to your professor.'},
  {id=>'web.local_server',name_bs=>'Lokalni web server',name_en=>'Local Web Server',criteria_bs=>'Pripremite lokalni Apache ili NGINX server i prikažite stranicu.',criteria_en=>'Set up a local Apache or NGINX server and display a page.'},
  {id=>'database.builder',name_bs=>'Graditelj baze',name_en=>'Database Builder',criteria_bs=>'Pripremite MariaDB ili MySQL i koristite osnovne SQL naredbe.',criteria_en=>'Set up MariaDB or MySQL and use basic SQL commands.'},
  {id=>'dancer2.web_app_builder',name_bs=>'Graditelj web aplikacije',name_en=>'Web App Builder',criteria_bs=>'Napravite jednostavnu Dancer2 aplikaciju i otvorite je lokalno.',criteria_en=>'Build a simple Dancer2 application and open it locally.'},
);
my @MEDALS=(
  {id=>'medal.linux_foundations',name_bs=>'Osnove Linuxa',name_en=>'Linux Foundations',prerequisites=>[qw(linux.safe_start linux.pathfinder vim.text_editor)]},
  {id=>'medal.terminal_and_systems',name_bs=>'Terminal i sistemi',name_en=>'Terminal and Systems',prerequisites=>[qw(linux.safe_start linux.pathfinder vim.text_editor tmux.session_manager lynx.terminal_explorer web.local_server database.builder)]},
  {id=>'medal.perl_builder',name_bs=>'Perl graditelj',name_en=>'Perl Builder',prerequisites=>[qw(linux.safe_start linux.pathfinder vim.text_editor tmux.session_manager lynx.terminal_explorer web.local_server database.builder perl.first_programs cpan.module_explorer dancer2.web_app_builder)]},
  {id=>'medal.perlacademy_graduate',name_bs=>'PerlAcademy diplomant',name_en=>'PerlAcademy Graduate',prerequisites=>[qw(linux.safe_start linux.pathfinder vim.text_editor tmux.session_manager lynx.terminal_explorer web.local_server database.builder perl.first_programs cpan.module_explorer dancer2.web_app_builder git.version_keeper)]},
);
sub competencies { return [map {{%$_}} @COMPETENCIES] }
sub medals { return [map {{%$_,prerequisites=>[ @{$_->{prerequisites}} ]}} @MEDALS] }
sub competency {
  my ($class,$id)=@_;
  croak 'invalid competency' unless defined($id) && !ref($id);
  for my $entry (@COMPETENCIES) {return {%$entry} if $entry->{id} eq $id}
  croak 'competency unavailable';
}
1;
