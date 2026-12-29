package Academy::Password;
use strict;
use warnings;
use Carp qw(croak);
use Encode qw(encode FB_CROAK);
use Crypt::Argon2 qw(argon2id_pass argon2id_verify);
use Crypt::URandom qw(urandom);
use Academy::CommonPasswords;
use Exporter 'import';
our @EXPORT_OK = qw(hash_password verify_password validate_new_password);

# A narrow wrapper around the maintained Argon2 implementation; this does not
# perform authentication, handle verification codes, or establish a session.
sub _bytes {
    my ($password) = @_;
    croak 'invalid password' if !defined($password) || ref($password);
    my $copy = "$password";
    my $bytes = encode('UTF-8', $copy, FB_CROAK);
    croak 'invalid password' if !length($bytes) || length($bytes) > 1024;
    return $bytes;
}

sub hash_password {
    my ($password) = @_;
    my $salt = urandom(16);
    croak 'random source unavailable' unless defined($salt) && length($salt) == 16;
    return argon2id_pass(_bytes($password), $salt, 3, '32M', 1, 32);
}

# This policy applies to new single-factor credentials, not to verification
# of existing hashes. Preserve spaces and case; do not impose composition rules.
sub validate_new_password {
    my ($password) = @_;
    croak 'password must contain at least 15 characters' if !defined($password) || ref($password) || length($password) < 15;
    _bytes($password);
    croak 'password is too common' if Academy::CommonPasswords->is_common($password);
    return 1;
}

sub verify_password {
    my ($encoded, $password) = @_;
    return 0 unless defined($encoded) && !ref($encoded) && $encoded =~ /\A\$argon2id\$v=19\$/;
    my $result = eval { argon2id_verify($encoded, _bytes($password)) };
    return $result ? 1 : 0;
}
1;
