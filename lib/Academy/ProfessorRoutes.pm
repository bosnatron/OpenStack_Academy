package Academy::ProfessorRoutes;
use strict;
use warnings;
use Dancer2 appname=>'Web';

sub install {
    get '/academy/professor' => sub {
        response_header 'Cache-Control'=>'no-store';
        unless (session('academy_unlocked') && Academy::ApiRoutes->professor_authorized(session->id)) {
            status 403;return 'Access unavailable';
        }
        require Academy::ReportExport;
        my $pdf_available=defined Academy::ReportExport::resolve_font_path(config->{academy_foundation}{report_font_path});
        return template 'AcademyProfessor',{authenticated=>1,professor_access=>1,unlocked=>1,previous_page=>'/',pdf_available=>$pdf_available};
    };
    return 1;
}
1;
