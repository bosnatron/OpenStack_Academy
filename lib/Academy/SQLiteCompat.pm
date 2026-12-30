package Academy::SQLiteCompat;
use strict;
use warnings;
use Carp qw(croak);
use DBI ();
use DBD::SQLite::Constants ();
use Encode ();

# Accept all Unicode scalar values, including noncharacters. Reject malformed
# Perl UTF-8, surrogate code points and values above U+10FFFF at bound input
# and fetch boundaries. Binary byte strings remain byte strings.
sub configure {
    my ($dbh) = @_;
    croak 'SQLite database required' unless ($dbh->{Driver}{Name} // '') eq 'SQLite';
    if (my $strict = DBD::SQLite::Constants->can('DBD_SQLITE_STRING_MODE_UNICODE_STRICT')) {
        $dbh->{sqlite_string_mode} = $strict->();
    } else {
        $dbh->{sqlite_unicode} = 1;
    }
    return $dbh if ref($dbh) eq 'Academy::SQLiteCompat::db';
    croak 'unsupported SQLite database handle class' unless ref($dbh) eq 'DBI::db';
    croak 'DBI handle subclassing unavailable' unless DBI->can('_set_isa') && DBI->can('_rebless');
    DBI::_set_isa(['Academy::SQLiteCompat'], 'DBI');
    DBI::_rebless($dbh, 'Academy::SQLiteCompat');
    $dbh->{RootClass} = 'Academy::SQLiteCompat';
    return $dbh;
}

sub require_write_transaction {
    my ($dbh, $academy_managed) = @_;
    if ($dbh->can('sqlite_txn_state')) {
        croak 'write transaction required' unless $dbh->sqlite_txn_state == 2;
        return 1;
    }
    # On old SQLite drivers only a transaction started by Academy itself is
    # eligible for nesting. Unknown external transactions fail closed.
    croak 'write transaction required' unless $academy_managed;
    # SQLite obtains the write transaction before any protected operation.
    # A stale read snapshot cannot be promoted while another writer intervenes:
    # SQLite reports BUSY and the operation fails before checking authority.
    $dbh->do('UPDATE academy_accounts SET id=id WHERE 0');
    return 1;
}

# Dancer may leave URL-encoded form bytes undecoded when a valid Unicode
# noncharacter is present. Decode those bytes once, then apply the same
# scalar policy used at the database boundary. Never guess a legacy encoding.
sub decode_form_value {
    my ($value) = @_;
    return undef unless defined $value;
    croak 'invalid form text' if ref $value;
    if (!utf8::is_utf8($value) && $value =~ /[\x80-\xFF]/) {
        $value = eval { Encode::decode('utf8',$value,Encode::FB_CROAK() | Encode::LEAVE_SRC()) };
        croak 'invalid UTF-8 in form text' if $@;
    }
    _validate($value);
    return $value;
}

# Encode Perl scalar values directly into the database's declared encoding.
# Encode's strict UTF-16 codec treats valid noncharacters as errors, so form
# UTF-16 code units explicitly after applying the existing scalar policy.
sub encode_database_text {
    my ($value,$encoding) = @_;
    croak 'invalid material content' unless defined($value) && !ref($value);
    croak 'unsupported SQLite text encoding' unless defined($encoding);
    _validate($value);
    return Encode::encode('utf8',$value,Encode::FB_CROAK() | Encode::LEAVE_SRC())
        if $encoding eq 'UTF-8';
    croak 'unsupported SQLite text encoding' unless $encoding eq 'UTF-16le' || $encoding eq 'UTF-16be';
    my @units;
    for my $point (unpack('U*',$value)) {
        if ($point <= 0xffff) {push @units,$point}
        else {my $n=$point-0x10000;push @units,0xd800+($n>>10),0xdc00+($n&0x3ff)}
    }
    return pack($encoding eq 'UTF-16le' ? 'v*' : 'n*',@units);
}

# SQLite casts TEXT to BLOB in the database's encoding. Decode one field at a
# time so a known malformed value can be withheld without hiding DB failures.
sub decode_database_blob {
    my ($bytes,$encoding) = @_;
    return (0,undef) unless defined($bytes) && !ref($bytes);
    my $text;
    if ($encoding eq 'UTF-8') {
        my $remaining=$bytes;
        $text=Encode::decode('utf8',$remaining,Encode::FB_QUIET());
        return (0,undef) if length $remaining;
    } elsif ($encoding eq 'UTF-16le' || $encoding eq 'UTF-16be') {
        return (0,undef) if length($bytes)%2;
        my @units=unpack($encoding eq 'UTF-16le' ? 'v*' : 'n*',$bytes);
        $text='';
        for (my $i=0; $i<@units; $i++) {
            my $u=$units[$i];
            if ($u>=0xD800 && $u<=0xDBFF) {
                return (0,undef) unless $i+1<@units && $units[$i+1]>=0xDC00 && $units[$i+1]<=0xDFFF;
                my $low=$units[++$i];
                $text.=chr(0x10000+(($u-0xD800)<<10)+($low-0xDC00));
            } elsif ($u>=0xDC00 && $u<=0xDFFF) {
                return (0,undef);
            } else {$text.=chr($u)}
        }
    } else {croak 'unsupported SQLite text encoding'}
    return (0,undef) if utf8::is_utf8($text) && (!utf8::valid($text) || $text =~ /[^\x{0}-\x{D7FF}\x{E000}-\x{10FFFF}]/);
    return (1,$text);
}

sub _validate {
    my ($value) = @_;
    return unless defined $value;
    if (ref($value) eq 'ARRAY') { _validate($_) for @$value; return }
    if (ref($value) eq 'HASH')  { _validate($_) for keys %$value, values %$value; return }
    return if ref($value) || !utf8::is_utf8($value);
    croak 'invalid UTF-8 in SQLite text' unless utf8::valid($value);
    croak 'invalid Unicode scalar in SQLite text'
        if $value =~ /[^\x{0}-\x{D7FF}\x{E000}-\x{10FFFF}]/;
    return;
}

our @ISA = ('DBI');

package Academy::SQLiteCompat::db;
our @ISA = ('DBI::db');
{
    my $original = DBI::db->can('do') or die 'missing DBI method do';
    sub do {
        Academy::SQLiteCompat::_validate($_) for @_[3..$#_];
        return $original->(@_);
    }
}
for my $method (qw(selectrow_array selectrow_arrayref selectrow_hashref selectall_arrayref selectall_hashref selectcol_arrayref)) {
    my $original = DBI::db->can($method) or die "missing DBI method $method";
    no strict 'refs';
    *{$method} = sub {
        my $start = $method eq 'selectall_hashref' ? 4 : 3;
        Academy::SQLiteCompat::_validate($_) for @_[$start..$#_];
        my $want = wantarray;
        if (!defined($want) || $want) {
            my @value = $original->(@_);
            Academy::SQLiteCompat::_validate(\@value);
            return $want ? @value : ();
        }
        if ($method eq 'selectrow_array') {
            my @value = $original->(@_);
            Academy::SQLiteCompat::_validate(\@value);
            return $value[0];
        }
        my $value = $original->(@_);
        Academy::SQLiteCompat::_validate($value);
        return $value;
    };
}

package Academy::SQLiteCompat::st;
our @ISA = ('DBI::st');
for my $method (qw(execute bind_param bind_param_array bind_param_inout)) {
    my $original = DBI::st->can($method) or die "missing DBI method $method";
    no strict 'refs';
    *{$method} = sub {
        if ($method eq 'execute') {
            Academy::SQLiteCompat::_validate($_) for @_[1..$#_];
        } elsif ($method eq 'bind_param_inout' && ref($_[2]) eq 'SCALAR') {
            Academy::SQLiteCompat::_validate(${$_[2]});
        } else {
            Academy::SQLiteCompat::_validate($_[2]);
        }
        return $original->(@_);
    };
}
{
    my $original = DBI::st->can('execute_for_fetch') or die 'missing DBI method execute_for_fetch';
    sub execute_for_fetch {
        my ($sth,$fetch,@rest) = @_;
        return $original->(@_) unless ref($fetch) eq 'CODE';
        my $checked = sub {
            my $tuple = $fetch->(@_);
            Academy::SQLiteCompat::_validate($tuple);
            return $tuple;
        };
        return $original->($sth,$checked,@rest);
    }
}
{
    my $original = DBI::st->can('execute_array') or die 'missing DBI method execute_array';
    sub execute_array {
        my ($sth,$attr,@values) = @_;
        Academy::SQLiteCompat::_validate($_) for @values;
        if (ref($attr) eq 'HASH' && ref($attr->{ArrayTupleFetch}) eq 'CODE') {
            my %copy = %$attr;
            my $fetch = $copy{ArrayTupleFetch};
            $copy{ArrayTupleFetch} = sub {
                my $tuple = $fetch->(@_);
                Academy::SQLiteCompat::_validate($tuple);
                return $tuple;
            };
            return $original->($sth,\%copy,@values);
        }
        return $original->(@_);
    }
}
for my $method (qw(fetch fetchrow_array fetchrow_arrayref fetchrow_hashref fetchall_arrayref fetchall_hashref)) {
    my $original = DBI::st->can($method) or die "missing DBI method $method";
    no strict 'refs';
    *{$method} = sub {
        my $want = wantarray;
        if (!defined($want) || $want) {
            my @value = $original->(@_);
            Academy::SQLiteCompat::_validate(\@value);
            return $want ? @value : ();
        }
        if ($method eq 'fetchrow_array') {
            my @value = $original->(@_);
            Academy::SQLiteCompat::_validate(\@value);
            return $value[-1];
        }
        my $value = $original->(@_);
        Academy::SQLiteCompat::_validate($value);
        return $value;
    };
}
1;
