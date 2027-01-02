package Academy::ReportExport;
use strict;
use warnings;
use utf8;
use Carp qw(croak);
use Text::CSV_XS;
use PDF::API2;
use Encode qw(encode);
use POSIX qw(strftime);
use File::Basename qw(dirname);
use File::Spec;

# Internal renderer. A verified professor/administrator boundary must supply
# the class report. The font path comes from trusted setup, never a request.
sub new {my ($class,%args)=@_;return bless {font_path=>$args{font_path}},$class}
sub resolve_font_path {
    my ($font)=@_;
    return $font if defined($font) && !ref($font) && -f $font && -r $font;
    my $bundled=File::Spec->catfile(dirname(__FILE__),'..','..','share','fonts','DejaVuSans.ttf');
    return -f $bundled && -r $bundled ? $bundled : undef;
}
sub _safe_cell {
    my ($value,$spreadsheet)=@_;$value='' unless defined $value;
    croak 'invalid report value' if ref($value);
    return "'".$value if $spreadsheet && $value =~ /\A(?:[\t\r\n]|[\p{White_Space}\x00-\x1f]*[=+\-\@])/u;
    return "$value";
}
sub _xml_escape {my $v=defined($_[0]) ? "$_[0]" : '';croak 'invalid XML character' if $v =~ /[^\x{09}\x{0A}\x{0D}\x{20}-\x{D7FF}\x{E000}-\x{FFFD}\x{10000}-\x{10FFFF}]/; $v =~ s/&/&amp;/g;$v =~ s/</&lt;/g;$v =~ s/>/&gt;/g;$v =~ s/"/&quot;/g;$v =~ s/'/&apos;/g;return $v}
sub _date {return strftime('%Y-%m-%d %H:%M:%S UTC',gmtime($_[0]))}
sub _duration {my $n=0+$_[0];return sprintf '%d h %d min %d s',int($n/3600),int(($n%3600)/60),$n%60}
sub render {
    my ($self,%args)=@_;my $report=$args{report};my $format=$args{format};my $lang=$args{language} // 'bs';
    croak 'invalid report' unless ref($report) eq 'HASH' && ref($report->{class}) eq 'HASH' && ref($report->{results}) eq 'ARRAY' && ref($report->{members}) eq 'ARRAY';
    croak 'invalid language' unless $lang eq 'bs' || $lang eq 'en';
    croak 'invalid format' unless defined($format) && !ref($format) && ($format eq 'csv' || $format eq 'pdf' || $format eq 'xml');
    my $class=$report->{class};
    my (@rows,%seen);
    my %bosnian=(FAIL=>'NIJE POLOŽENO',PASS=>'POLOŽENO','ALMOST PERFECT'=>'SKORO SAVRŠENO',PERFECT=>'SAVRŠENO');
    for my $row (@{$report->{results}}) {
        croak 'invalid report row' unless ref($row) eq 'HASH';
        $seen{$row->{learner_id}}=1 if defined $row->{learner_id};
        my $result=$lang eq 'bs' && exists($bosnian{$row->{result} // ''}) ? $bosnian{$row->{result}} : $row->{result};
        push @rows,[map {_safe_cell($_,$format eq 'csv')} ($class->{school},$class->{city},$class->{grade},$class->{academic_year},$class->{course},
          $row->{learner_id},$row->{lesson_id},$row->{attempt_id},$row->{score},$result,$row->{username})];
    }
    for my $member (@{$report->{members}}) {
        croak 'invalid report member' unless ref($member) eq 'HASH' && defined($member->{learner_id}) && !ref($member->{learner_id});
        next if $seen{$member->{learner_id}};
        push @rows,[map {_safe_cell($_,$format eq 'csv')} ($class->{school},$class->{city},$class->{grade},$class->{academic_year},$class->{course},$member->{learner_id},'','','','',$member->{username})];
    }
    my @header=$lang eq 'bs'
      ? ('Škola','Grad','Razred','Školska godina','Kurs','Učenik ID','Lekcija ID','Pokušaj ID','Bodovi','Rezultat','Korisničko ime')
      : ('School','City','Class','Academic year','Course','Learner ID','Lesson ID','Attempt ID','Score','Result','Username');
    if ($format eq 'xml') {
        my $out='<?xml version="1.0" encoding="UTF-8"?>'."\n".'<class_report language="'._xml_escape($lang).'">'."\n";
        $out.='  <class id="'._xml_escape($class->{id}).'" school="'._xml_escape($class->{school}).'" city="'._xml_escape($class->{city}).'" grade="'._xml_escape($class->{grade}).'" academic_year="'._xml_escape($class->{academic_year}).'" course="'._xml_escape($class->{course}).'" />'."\n";
        for my $member (@{$report->{members}}) {
            $out.='  <member learner_id="'._xml_escape($member->{learner_id}).'" username="'._xml_escape($member->{username}).'" registered_at="'._xml_escape(defined($member->{registered_at}) ? _date($member->{registered_at}) : '').'" />'."\n";
        }
        for my $row (@{$report->{study_times} // []}) {
            $out.='  <study learner_id="'._xml_escape($row->{learner_id}).'" username="'._xml_escape($row->{username}).'" lesson_id="'._xml_escape($row->{lesson_id}).'" started_at="'._xml_escape(_date($row->{started_at})).'" study_seconds="'._xml_escape($row->{total_seconds}).'" overall_seconds="'._xml_escape($row->{overall_seconds}).'" />'."\n";
        }
        for my $row (@{$report->{results}}) {
            $out.='  <assessment learner_id="'._xml_escape($row->{learner_id}).'" lesson_id="'._xml_escape($row->{lesson_id}).'" attempt_id="'._xml_escape($row->{attempt_id}).'" score="'._xml_escape($row->{score}).'" result="'._xml_escape($row->{result}).'" />'."\n";
        }
        return encode('UTF-8',$out."</class_report>\n");
    }
    if ($format eq 'csv') {
        my $csv=Text::CSV_XS->new({binary=>1,eol=>"\r\n"}) or croak 'CSV unavailable';
        my $bytes='';open my $fh,'>:encoding(UTF-8)',\$bytes or croak 'CSV unavailable';
        $csv->print($fh,\@header) or croak 'CSV unavailable';
        $csv->print($fh,$_) or croak 'CSV unavailable' for @rows;
        close $fh or croak 'CSV unavailable';
        return $bytes;
    }
    my $font_path=resolve_font_path($self->{font_path});
    croak 'PDF font unavailable' unless defined($font_path) && !ref($font_path) && -f $font_path && -r $font_path;
    my $pdf=PDF::API2->new;my $font=$pdf->ttfont($font_path,embed=>1);my ($page,$text,$y);
    my $new_page=sub {$page=$pdf->page;$page->mediabox('A4');$text=$page->text;$text->font($font,10);$y=795};
    my $line=sub {
        my ($line)=@_;
        # Wrap at character boundaries so long, unbroken values cannot leave the page.
        my $piece='';
        for my $char (split //,$line) {
            if (length($piece) && $text->advancewidth($piece.$char)>495) {
                $new_page->() if $y<50;$text->translate(45,$y);$text->text($piece);$y-=15;$piece='';
            }
            $piece.=$char;
        }
        $new_page->() if $y<50;$text->translate(45,$y);$text->text($piece);$y-=15;
    };
    $new_page->();
    $line->($lang eq 'bs' ? 'Izvještaj o napretku' : 'Progress report');
    for my $index (0..4) {$line->($header[$index].': '.(_safe_cell((@$class{qw(school city grade academic_year course)})[$index],0)))}
    $line->(join(' | ',@header[5..10]));
    for my $row (@rows) {$line->(join(' | ',@$row[5..10]))}
    $line->($lang eq 'bs' ? 'Vrijeme učenja' : 'Study time');
    for my $row (@{$report->{study_times} // []}) {
        my $started=$lang eq 'bs' ? 'Početak' : 'Started';my $total=$lang eq 'bs' ? 'Ukupno' : 'Overall';
        $line->(join(' | ',_safe_cell($row->{username}//$row->{learner_id},0),$header[6].': '.$row->{lesson_id},$started.': '._date($row->{started_at}),_duration($row->{total_seconds}),$total.': '._duration($row->{overall_seconds})));
    }
    return $pdf->to_string;
}
1;
