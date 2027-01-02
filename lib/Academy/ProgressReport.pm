package Academy::ProgressReport;
use strict;
use warnings;
use utf8;
use Carp qw(croak);
use Encode qw(encode);
use POSIX qw(strftime);
use File::Basename qw(dirname);
use File::Spec;
use Academy::Assessment;
use Academy::AchievementCatalog;
use Academy::Storage qw(require_learner_admitted);

sub new { my ($class,%args)=@_; return bless {dbh=>$args{dbh},font_path=>$args{font_path}},$class }
sub _date { return defined($_[0]) ? strftime('%Y-%m-%d %H:%M:%S UTC',gmtime($_[0])) : '' }
sub _duration { my ($seconds)=@_;return sprintf '%d h %d min %d s',int($seconds/3600),int(($seconds%3600)/60),$seconds%60 }
sub _esc { my $v=defined($_[0]) ? "$_[0]" : ''; $v =~ s/&/&amp;/g; $v =~ s/</&lt;/g; $v =~ s/>/&gt;/g; $v =~ s/"/&quot;/g; $v =~ s/'/&apos;/g; return $v }
sub _scope {
    my ($dbh,$learner,$class)=@_;
    my $ok=eval {Academy::Assessment::_require_class_membership($dbh,$learner,$class);1};
    unless ($ok) {my $err=$@; die $err unless $err =~ /\A(?:class unavailable|independent admission unavailable)/}
    return $ok ? 1 : 0;
}
# Caller holds the authenticated learner's transaction. No caller-supplied
# account identifier or submitted work is included in the report.
sub collect {
    my ($self,$learner)=@_; my $dbh=$self->{dbh};require_learner_admitted($dbh,$learner);
    my $now=int(time);
    my $lessons=$dbh->selectall_arrayref(q{SELECT l.id,l.position,b.competency_id,s.started_at,s.accumulated_seconds,
      EXISTS(SELECT 1 FROM academy_study_activity_tabs t WHERE t.learner_id=s.learner_id AND t.lesson_id=s.lesson_id
        AND t.closed=0 AND t.last_seen>=? AND t.last_interaction+300>CAST(? AS INTEGER)) AS running
      FROM academy_study_time s JOIN academy_lessons l ON l.id=s.lesson_id
      LEFT JOIN academy_competency_bindings b ON b.lesson_id=l.id
      WHERE s.learner_id=? ORDER BY l.position},{Slice=>{}},$now-25,$now,$learner);
    my $overall=0;
    for my $l (@$lessons) {
        $l->{total_seconds}=0+$l->{accumulated_seconds};
        $overall+=$l->{total_seconds};
    }
    my $attempts=$dbh->selectall_arrayref(q{SELECT id,lesson_id,class_id,score,result,graded_at FROM assessment_attempts
      WHERE learner_id=? AND state='graded' AND invalidated=0 ORDER BY id},{Slice=>{}},$learner);
    $attempts=[grep {_scope($dbh,$learner,$_->{class_id})} @$attempts];
    my $practicals=$dbh->selectall_arrayref(q{SELECT s.id,s.competency_id,b.lesson_id,s.class_id,s.reviewed_at
      FROM academy_practical_submissions s JOIN academy_competency_bindings b ON b.competency_id=s.competency_id
      WHERE s.learner_id=? AND s.status='approved' AND s.reviewed_by IS NOT NULL AND s.reviewed_at IS NOT NULL ORDER BY s.id},{Slice=>{}},$learner);
    $practicals=[grep {_scope($dbh,$learner,$_->{class_id})} @$practicals];
    croak 'completed work unavailable' unless @$attempts || @$practicals;
    return {learner_id=>$learner,generated_at=>$now,overall_seconds=>$overall,lessons=>$lessons,attempts=>$attempts,practicals=>$practicals};
}
sub render {
    my ($self,%args)=@_; my $r=$args{report}; my $lang=$args{language}; my $format=$args{format};
    croak 'invalid language' unless defined($lang) && !ref($lang) && ($lang eq 'bs' || $lang eq 'en');
    croak 'invalid format' unless defined($format) && !ref($format) && ($format eq 'xml' || $format eq 'pdf');
    my %names=map {$_->{id}=>$_->{"name_$lang"}} @{Academy::AchievementCatalog->competencies};
    my %v=$lang eq 'bs' ? (title=>'Izvještaj o napretku',learner=>'Učenik ID',generated=>'Izrađeno',lesson=>'Lekcija',started=>'Početak učenja',total=>'Utrošeno vrijeme učenja',assessment=>'Završen upitnik',score=>'Bodovi',result=>'Rezultat',date=>'Datum završetka',practical=>'Praktični rad odobren',running=>'Vrijeme učenja se trenutno računa',paused=>'Vrijeme učenja je pauzirano') : (title=>'Progress report',learner=>'Learner ID',generated=>'Generated',lesson=>'Lesson',started=>'Study started',total=>'Study time',assessment=>'Completed assessment',score=>'Score',result=>'Result',date=>'Completion date',practical=>'Practical work approved',running=>'Study timer running',paused=>'Study timer paused');
    my %results=$lang eq 'bs' ? (FAIL=>'NIJE POLOŽENO',PASS=>'POLOŽENO','ALMOST PERFECT'=>'SKORO SAVRŠENO',PERFECT=>'SAVRŠENO') : (FAIL=>'FAIL',PASS=>'PASS','ALMOST PERFECT'=>'ALMOST PERFECT',PERFECT=>'PERFECT');
    my $overall_label=$lang eq 'bs' ? 'Ukupno vrijeme učenja' : 'Overall study time';
    my @lines=($v{title},"$v{learner}: $r->{learner_id}","$v{generated}: "._date($r->{generated_at}),"$overall_label: "._duration($r->{overall_seconds}));
    my $xml='<?xml version="1.0" encoding="UTF-8"?>'."\n".'<progress language="'._esc($lang).'" learner_id="'._esc($r->{learner_id}).'" generated_at="'._esc(_date($r->{generated_at})).'" overall_study_seconds="'._esc($r->{overall_seconds}).'">'."\n";
    for my $l (@{$r->{lessons}}) {
        my $name=$names{$l->{competency_id}//''}//''; my $state=$l->{running} ? $v{running} : $v{paused};
        push @lines,"$v{lesson} $l->{position}: $name","$v{started}: "._date($l->{started_at}),"$v{total}: "._duration($l->{total_seconds}),$state;
        $xml.='  <lesson id="'._esc($l->{id}).'" position="'._esc($l->{position}).'" competency_id="'._esc($l->{competency_id}).'" name="'._esc($name).'" started_at="'._esc(_date($l->{started_at})).'" study_seconds="'._esc($l->{total_seconds}).'" timer="'.($l->{running}?'running':'paused').'" />'."\n";
    }
    for my $a (@{$r->{attempts}}) {
        my $result=$results{$a->{result}} // croak 'invalid result';
        push @lines,"$v{assessment} #$a->{id} · $v{lesson} ID $a->{lesson_id}","$v{score}: $a->{score}/10 · $v{result}: $result","$v{date}: "._date($a->{graded_at});
        $xml.='  <assessment id="'._esc($a->{id}).'" lesson_id="'._esc($a->{lesson_id}).'" score="'._esc($a->{score}).'" result="'._esc($a->{result}).'" result_label="'._esc($result).'" completed_at="'._esc(_date($a->{graded_at})).'" />'."\n";
    }
    for my $p (@{$r->{practicals}}) {
        my $name=$names{$p->{competency_id}} // croak 'invalid competency';
        push @lines,"$v{practical}: $name","$v{date}: "._date($p->{reviewed_at});
        $xml.='  <practical competency_id="'._esc($p->{competency_id}).'" lesson_id="'._esc($p->{lesson_id}).'" name="'._esc($name).'" approved_at="'._esc(_date($p->{reviewed_at})).'" />'."\n";
    }
    $xml.="</progress>\n";
    return encode('UTF-8',$xml) if $format eq 'xml';
    require PDF::API2;
    my $font_path=$self->{font_path};
    $font_path=File::Spec->catfile(dirname(__FILE__),'..','..','share','fonts','DejaVuSans.ttf') unless defined($font_path) && !ref($font_path) && -r $font_path;
    croak 'PDF font unavailable' unless -f $font_path && -r $font_path;
    my $pdf=PDF::API2->new; my $font=$pdf->ttfont($font_path,embed=>1);my ($page,$text,$y);
    my $new=sub {$page=$pdf->page;$page->mediabox('A4');$text=$page->text;$text->font($font,10);$y=795};$new->();
    for my $line (@lines) {
        my $piece='';
        for my $ch (split //,$line) {
            if (length($piece) && $text->advancewidth($piece.$ch)>495) {$new->() if $y<50;$text->translate(45,$y);$text->text($piece);$y-=15;$piece=''}
            $piece.=$ch;
        }
        $new->() if $y<50;$text->translate(45,$y);$text->text($piece);$y-=15;
    }
    return $pdf->to_string;
}
1;
