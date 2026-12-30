package Academy::TeachingMaterials;
use strict;
use warnings;
use Carp qw(croak);
use DBI ();
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_active_role);
use Academy::School ();
use Academy::SQLiteCompat ();

# Internal service. Actor identity must come from the server-side session.
# Content is plain text; any HTML presentation must escape it on output.
sub _text {
    my ($value,$limit)=@_;
    croak 'invalid material content' unless defined($value) && !ref($value) && length($value)<=$limit
      && $value =~ /\S/ && $value !~ /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/;
    return $value;
}
sub _language {
    my ($lang)=@_;
    croak 'unsupported language' unless defined($lang) && !ref($lang) && ($lang eq 'bs' || $lang eq 'en');
    return $lang;
}
sub _audit {
    my ($dbh,$admin,$material,$action,$revision)=@_;
    $dbh->do('INSERT INTO academy_material_audit(actor_id,material_id,action,revision) VALUES(?,?,?,?)',undef,$admin,$material,$action,$revision);
}
# Read every material field as its stored bytes. Fetching SQLite TEXT through
# a driver first can silently replace malformed UTF-16 before validation.
sub _decode_material_fields {
    my ($dbh,$row)=@_;
    my ($encoding)=$dbh->selectrow_array('PRAGMA encoding');
    croak 'unsupported SQLite text encoding' unless defined($encoding) && $encoding =~ /\A(?:UTF-8|UTF-16le|UTF-16be)\z/;
    for my $name (qw(title_bs title_en body_bs body_en)) {
        my $bytes=delete $row->{"_raw_$name"};
        my ($ok,$value)=Academy::SQLiteCompat::decode_database_blob($bytes,$encoding);
        croak 'invalid material content' unless $ok;
        $row->{$name}=$value;
    }
    return $row;
}

sub _material_write_bytes {
    my ($dbh,$values)=@_;
    my ($encoding)=$dbh->selectrow_array('PRAGMA encoding');
    croak 'unsupported SQLite text encoding' unless defined($encoding) && $encoding =~ /\A(?:UTF-8|UTF-16le|UTF-16be)\z/;
    return [map {Academy::SQLiteCompat::encode_database_text($_,$encoding)} @$values];
}
sub _bind_material_bytes {
    my ($sth,$start,$bytes)=@_;
    $sth->bind_param($start+$_,$bytes->[$_],DBI::SQL_BLOB()) for 0..3;
}
sub _verify_material_write {
    my ($dbh,$id,$values,$bytes)=@_;
    my @names=qw(title_bs title_en body_bs body_en);
    my $row=$dbh->selectrow_hashref(q{SELECT
      CAST(title_bs AS BLOB) AS _raw_title_bs,CAST(title_en AS BLOB) AS _raw_title_en,
      CAST(body_bs AS BLOB) AS _raw_body_bs,CAST(body_en AS BLOB) AS _raw_body_en,
      typeof(title_bs) AS _type_title_bs,typeof(title_en) AS _type_title_en,
      typeof(body_bs) AS _type_body_bs,typeof(body_en) AS _type_body_en
      FROM academy_teaching_materials WHERE id=?},undef,$id);
    croak 'material write verification failed' unless $row;
    for my $i (0..3) {
        my $name=$names[$i];
        croak 'material write verification failed' unless ($row->{"_type_$name"} // '') eq 'text'
            && defined($row->{"_raw_$name"}) && $row->{"_raw_$name"} eq $bytes->[$i];
        delete $row->{"_type_$name"};
    }
    _decode_material_fields($dbh,$row);
    for my $i (0..3) {
        croak 'material write verification failed' unless $row->{$names[$i]} eq $values->[$i];
    }
    return 1;
}
sub create {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $lesson=valid_id($args{lesson_id});my $kind=$args{kind};
    croak 'invalid material type' unless defined($kind) && !ref($kind) && ($kind eq 'teaching' || $kind eq 'solution');
    my @values=(_text($args{title_bs},200),_text($args{title_en},200),_text($args{body_bs},100_000),_text($args{body_en},100_000));
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        croak 'lesson unavailable' unless $dbh->selectrow_array('SELECT 1 FROM academy_lessons WHERE id=?',undef,$lesson);
        my $bytes=_material_write_bytes($dbh,\@values);
        my $sth=$dbh->prepare(q{INSERT INTO academy_teaching_materials(lesson_id,kind,title_bs,title_en,body_bs,body_en)
          VALUES(?,?,CAST(? AS TEXT),CAST(? AS TEXT),CAST(? AS TEXT),CAST(? AS TEXT))});
        $sth->bind_param(1,$lesson);$sth->bind_param(2,$kind);_bind_material_bytes($sth,3,$bytes);$sth->execute;
        my $id=$dbh->sqlite_last_insert_rowid;_audit($dbh,$admin,$id,'create',1);
        _verify_material_write($dbh,$id,\@values,$bytes);return $id;
    });
}
sub update {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $id=valid_id($args{material_id});my $revision=valid_id($args{expected_revision});
    my @values=(_text($args{title_bs},200),_text($args{title_en},200),_text($args{body_bs},100_000),_text($args{body_en},100_000));
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $bytes=_material_write_bytes($dbh,\@values);
        my $sth=$dbh->prepare(q{UPDATE academy_teaching_materials SET title_bs=CAST(? AS TEXT),title_en=CAST(? AS TEXT),
          body_bs=CAST(? AS TEXT),body_en=CAST(? AS TEXT),status='draft',revision=revision+1 WHERE id=? AND revision=?});
        _bind_material_bytes($sth,1,$bytes);$sth->bind_param(5,$id);$sth->bind_param(6,$revision);my $changed=$sth->execute;
        croak 'material unavailable or changed' unless $changed==1;
        _audit($dbh,$admin,$id,'update',$revision+1);
        _verify_material_write($dbh,$id,\@values,$bytes);return 1;
    });
}
sub set_status {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $id=valid_id($args{material_id});my $revision=valid_id($args{expected_revision});
    my $status=$args{status};croak 'invalid material status' unless defined($status) && !ref($status) && ($status eq 'published' || $status eq 'withdrawn');
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        if ($status eq 'published') {
            my $current=$dbh->selectrow_hashref(q{SELECT CAST(title_bs AS BLOB) AS _raw_title_bs,CAST(title_en AS BLOB) AS _raw_title_en,
              CAST(body_bs AS BLOB) AS _raw_body_bs,CAST(body_en AS BLOB) AS _raw_body_en FROM academy_teaching_materials
              WHERE id=? AND revision=? AND status<>?},undef,$id,$revision,$status);
            croak 'material unavailable or changed' unless $current;
            _decode_material_fields($dbh,$current);
            _text($current->{title_bs},200);_text($current->{title_en},200);
            _text($current->{body_bs},100_000);_text($current->{body_en},100_000);
        }
        my $changed=$dbh->do('UPDATE academy_teaching_materials SET status=?,revision=revision+1 WHERE id=? AND revision=? AND status<>?',undef,$status,$id,$revision,$status);
        croak 'material unavailable or changed' unless $changed==1;
        _audit($dbh,$admin,$id,$status eq 'published' ? 'publish' : 'withdraw',$revision+1);return 1;
    });
}
sub _read_rows {
    my ($dbh,$lesson,$lang,$published,$notice)=@_;
    croak 'invalid notice target' if defined($notice) && ref($notice) ne 'SCALAR';
    my ($encoding)=$dbh->selectrow_array('PRAGMA encoding');
    croak 'unsupported SQLite text encoding' unless defined($encoding) && $encoding =~ /\A(?:UTF-8|UTF-16le|UTF-16be)\z/;
    my $where=$published ? q{ AND status='published'} : '';
    my $sth=$dbh->prepare(qq{SELECT id,kind,status,revision,CAST(title_$lang AS BLOB) AS raw_title,CAST(body_$lang AS BLOB) AS raw_body
      FROM academy_teaching_materials WHERE lesson_id=?$where ORDER BY id});
    $sth->execute($lesson);
    my (@rows,$missing);$missing=0;
    while (my $row=$sth->fetchrow_hashref) {
        my ($title_ok,$title)=Academy::SQLiteCompat::decode_database_blob($row->{raw_title},$encoding);
        my ($body_ok,$body)=Academy::SQLiteCompat::decode_database_blob($row->{raw_body},$encoding);
        if (!$title_ok || !$body_ok) {$missing++;next}
        my $item={id=>$row->{id},kind=>$row->{kind},revision=>$row->{revision},title=>$title,body=>$body};
        $item->{status}=$row->{status} unless $published;
        push @rows,$item;
    }
    # Older internal callers cannot display an availability notice.  Avoid
    # returning an indistinguishable empty list when every row is damaged.
    croak 'material unavailable' if $missing && !@rows && !defined $notice;
    $$notice=$missing if defined $notice;
    return \@rows;
}
sub preview {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $lesson=valid_id($args{lesson_id});my $lang=_language($args{language} // 'bs');
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        return _read_rows($dbh,$lesson,$lang,0,$args{unavailable});
    });
}
sub detail {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $id=valid_id($args{material_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $row=$dbh->selectrow_hashref(q{SELECT id,lesson_id,kind,status,revision,
          CAST(title_bs AS BLOB) AS _raw_title_bs,CAST(title_en AS BLOB) AS _raw_title_en,
          CAST(body_bs AS BLOB) AS _raw_body_bs,CAST(body_en AS BLOB) AS _raw_body_en
          FROM academy_teaching_materials WHERE id=?},undef,$id);
        croak 'material unavailable' unless $row;
        return _decode_material_fields($dbh,$row);
    });
}
sub for_professor {
    my ($self,%args)=@_;
    my $professor=valid_id($args{professor_id});my $lesson=valid_id($args{lesson_id});my $lang=_language($args{language} // 'bs');
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};Academy::School::_professor($dbh,$professor);
        return _read_rows($dbh,$lesson,$lang,1,$args{unavailable});
    });
}
1;
