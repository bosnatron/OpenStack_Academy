package Academy::TeachingMaterials;
use strict;
use warnings;
use Carp qw(croak);
use parent 'Academy::Storage';
use Academy::Storage qw(valid_id require_active_role);
use Academy::School ();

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
sub create {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $lesson=valid_id($args{lesson_id});my $kind=$args{kind};
    croak 'invalid material type' unless defined($kind) && !ref($kind) && ($kind eq 'teaching' || $kind eq 'solution');
    my @values=(_text($args{title_bs},200),_text($args{title_en},200),_text($args{body_bs},100_000),_text($args{body_en},100_000));
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        croak 'lesson unavailable' unless $dbh->selectrow_array('SELECT 1 FROM academy_lessons WHERE id=?',undef,$lesson);
        $dbh->do(q{INSERT INTO academy_teaching_materials(lesson_id,kind,title_bs,title_en,body_bs,body_en) VALUES(?,?,?,?,?,?)},undef,$lesson,$kind,@values);
        my $id=$dbh->sqlite_last_insert_rowid;_audit($dbh,$admin,$id,'create',1);return $id;
    });
}
sub update {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $id=valid_id($args{material_id});my $revision=valid_id($args{expected_revision});
    my @values=(_text($args{title_bs},200),_text($args{title_en},200),_text($args{body_bs},100_000),_text($args{body_en},100_000));
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $changed=$dbh->do(q{UPDATE academy_teaching_materials SET title_bs=?,title_en=?,body_bs=?,body_en=?,status='draft',revision=revision+1 WHERE id=? AND revision=?},undef,@values,$id,$revision);
        croak 'material unavailable or changed' unless $changed==1;
        _audit($dbh,$admin,$id,'update',$revision+1);return 1;
    });
}
sub set_status {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $id=valid_id($args{material_id});my $revision=valid_id($args{expected_revision});
    my $status=$args{status};croak 'invalid material status' unless defined($status) && !ref($status) && ($status eq 'published' || $status eq 'withdrawn');
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $changed=$dbh->do('UPDATE academy_teaching_materials SET status=?,revision=revision+1 WHERE id=? AND revision=? AND status<>?',undef,$status,$id,$revision,$status);
        croak 'material unavailable or changed' unless $changed==1;
        _audit($dbh,$admin,$id,$status eq 'published' ? 'publish' : 'withdraw',$revision+1);return 1;
    });
}
sub preview {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $lesson=valid_id($args{lesson_id});my $lang=_language($args{language} // 'bs');
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        return $dbh->selectall_arrayref(qq{SELECT id,kind,status,revision,title_$lang AS title,body_$lang AS body FROM academy_teaching_materials WHERE lesson_id=? ORDER BY id},{Slice=>{}},$lesson);
    });
}
sub detail {
    my ($self,%args)=@_;
    my $admin=valid_id($args{administrator_id});my $id=valid_id($args{material_id});
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};require_active_role($dbh,$admin,'administrator');
        my $row=$dbh->selectrow_hashref(q{SELECT id,lesson_id,kind,status,revision,title_bs,title_en,body_bs,body_en
          FROM academy_teaching_materials WHERE id=?},undef,$id);
        croak 'material unavailable' unless $row;
        return $row;
    });
}
sub for_professor {
    my ($self,%args)=@_;
    my $professor=valid_id($args{professor_id});my $lesson=valid_id($args{lesson_id});my $lang=_language($args{language} // 'bs');
    return $self->_transaction(sub {
        my $dbh=$self->{dbh};Academy::School::_professor($dbh,$professor);
        return $dbh->selectall_arrayref(qq{SELECT id,kind,revision,title_$lang AS title,body_$lang AS body FROM academy_teaching_materials WHERE lesson_id=? AND status='published' ORDER BY id},{Slice=>{}},$lesson);
    });
}
1;
