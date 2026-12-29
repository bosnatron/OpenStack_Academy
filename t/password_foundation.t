use strict;
use warnings;
use utf8;
use Test::More;
use Academy::Password qw(hash_password verify_password);

my $first = hash_password('žuta-test-lozinka');
my $second = hash_password('žuta-test-lozinka');
like($first, qr/^\$argon2id\$v=19\$/, 'Argon2id encoding');
isnt($first, $second, 'independent salts for identical passwords');
ok(verify_password($first, 'žuta-test-lozinka'), 'correct Unicode password');
ok(!verify_password($first, 'wrong-password'), 'incorrect password rejected');
ok(!verify_password('not-a-hash', 'wrong-password'), 'malformed hash rejected');
ok(!verify_password($first, ''), 'empty password rejected');
ok(!verify_password($first, 'x' x 1025), 'oversized password rejected');
ok(!eval { hash_password(''); 1 }, 'empty password cannot be hashed');
ok(!eval { hash_password('x' x 1025); 1 }, 'oversized password cannot be hashed');
done_testing;
