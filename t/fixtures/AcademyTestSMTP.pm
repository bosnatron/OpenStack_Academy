package AcademyTestSMTP;
use strict;
use warnings;
use IO::Socket::INET;
use IO::Socket::SSL ();
use MIME::Base64 qw(decode_base64);
sub certificate {
    my ($dir,$openssl,$label,$name)=@_;my $key="$dir/$label.key";my $cert="$dir/$label.crt";
    my $pid=fork();die 'fork failed' unless defined $pid;
    if (!$pid) {
        open STDOUT,'>',"$dir/$label-openssl.log" or die $!;open STDERR,'>&STDOUT' or die $!;
        exec $openssl,'req','-x509','-newkey','rsa:2048','-nodes','-days','1','-keyout',$key,'-out',$cert,
          '-subj',"/CN=$name",'-addext',"subjectAltName=DNS:$name",'-addext','basicConstraints=critical,CA:TRUE';
        exit 127;
    }
    waitpid($pid,0);die 'fixture certificate unavailable' if $? != 0;
    return ($key,$cert);
}
sub fixture_server {
    my (%args)=@_;my $listener=IO::Socket::INET->new(LocalAddr=>'127.0.0.1',LocalPort=>$args{port} // 0,Listen=>1,ReuseAddr=>1) or die $!;
    my $port=$listener->sockport;pipe(my $read,my $write) or die $!;my $pid=fork();die 'fork failed' unless defined $pid;
    if (!$pid) {
        close $read;$SIG{PIPE}='IGNORE';$SIG{ALRM}=sub {print {$write} 'timeout';exit 0};alarm 15;
        my $socket=$listener->accept();unless ($socket) {print {$write} 'no-connection';exit 0}
        if ($args{tls}) {
            $socket=IO::Socket::SSL->start_SSL($socket,SSL_server=>1,SSL_cert_file=>$args{cert},SSL_key_file=>$args{key},SSL_verify_mode=>0);
            unless ($socket) {print {$write} 'handshake-rejected';exit 0}
        }
        $socket->autoflush(1);print {$socket} "220 localhost fictional SMTP\r\n";
        my ($in_data,$data,$upgraded)=(0,'',0);
        while (defined(my $line=<$socket>)) {
            if ($in_data) {
                if ($line eq ".\r\n" || $line eq ".\n") {print {$socket} "250 accepted\r\n";$in_data=0;my ($code)=$data =~ /(?<![0-9a-f])([0-9a-f]{64})(?![0-9a-f])/;print {$write} defined($code) ? ($args{capture_code} ? 'accepted-code:'.$code : 'accepted-code') : 'accepted-without-code';last}
                $data.=$line;next;
            }
            if ($line =~ /\AEHLO\b/i) {
                my $offer=($args{starttls} && !$upgraded) ? "250-STARTTLS\r\n" : '';
                print {$socket} "250-localhost\r\n${offer}250-AUTH PLAIN\r\n250 SIZE 100000\r\n";
            }
            elsif ($line =~ /\AAUTH PLAIN(?:\s+([^\s]+))?/i) {
                my $encoded=$1;
                unless (defined $encoded) {print {$socket} "334 \r\n";$encoded=<$socket>;defined($encoded) or last;$encoded =~ s/\s+\z//}
                my $value=decode_base64($encoded);
                if (!$args{auth_ok} || $value ne "\0fictional-user\0fictional-password") {print {$socket} "535 rejected\r\n";last}
                print {$socket} "235 authenticated\r\n";
            }
            elsif ($line =~ /\ASTARTTLS\b/i) {
                unless ($args{starttls} && !$upgraded) {print {$socket} "502 unavailable\r\n";last}
                print {$socket} "220 ready\r\n";
                $socket=IO::Socket::SSL->start_SSL($socket,SSL_server=>1,SSL_cert_file=>$args{cert},SSL_key_file=>$args{key},SSL_verify_mode=>0);
                unless ($socket) {print {$write} 'handshake-rejected';exit 0}
                $socket->autoflush(1);$upgraded=1;
            }
            elsif ($line =~ /\A(?:MAIL FROM|RCPT TO)\b/i) {print {$socket} "250 accepted\r\n"}
            elsif ($line =~ /\ADATA\b/i) {print {$socket} "354 send data\r\n";$in_data=1}
            elsif ($line =~ /\AQUIT\b/i) {print {$socket} "221 bye\r\n";last}
            else {print {$socket} "500 unsupported\r\n";last}
        }
        close $socket;close $write;exit 0;
    }
    close $write;close $listener;return ($port,$pid,$read);
}
1;
