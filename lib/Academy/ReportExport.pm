package Academy::ReportExport;
use strict;
use warnings;
use utf8;
use Carp qw(croak);
use Text::CSV_XS;
use PDF::API2;

# Internal renderer. A verified professor/administrator boundary must supply
# the class report. The font path comes from trusted setup, never a request.
sub new {my ($class,%args)=@_;return bless {font_path=>$args{font_path}},$class}
sub _safe_cell {
    my ($value,$spreadsheet)=@_;$value='' unless defined $value;
    croak 'invalid report value' if ref($value);
    return "'".$value if $spreadsheet && $value =~ /\A(?:[\t\r\n]|[\p{White_Space}\x00-\x1f]*[=+\-\@])/u;
    return "$value";
}
sub render {
    my ($self,%args)=@_;my $report=$args{report};my $format=$args{format};my $lang=$args{language} // 'bs';
    croak 'invalid report' unless ref($report) eq 'HASH' && ref($report->{class}) eq 'HASH' && ref($report->{results}) eq 'ARRAY' && ref($report->{members}) eq 'ARRAY';
    croak 'invalid language' unless $lang eq 'bs' || $lang eq 'en';
    croak 'invalid format' unless defined($format) && !ref($format) && ($format eq 'csv' || $format eq 'pdf');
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
    if ($format eq 'csv') {
        my $csv=Text::CSV_XS->new({binary=>1,eol=>"\r\n"}) or croak 'CSV unavailable';
        my $bytes='';open my $fh,'>:encoding(UTF-8)',\$bytes or croak 'CSV unavailable';
        $csv->print($fh,\@header) or croak 'CSV unavailable';
        $csv->print($fh,$_) or croak 'CSV unavailable' for @rows;
        close $fh or croak 'CSV unavailable';
        return $bytes;
    }
    my $font_path=$self->{font_path};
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
    return $pdf->to_string;
}
1;
