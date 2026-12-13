use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Disperl::Voice::Dave::Field256 qw(fe_from_int fe_from_bytes fe_to_bytes fe_inv fe_mul to_mont);
use Disperl::Voice::Dave::Scalar qw(sc_from_hex sc_to_hex sc_mul sc_inv sc_add sc_n_hex);
use Disperl::Voice::Dave::P256 qw(p256_pubkey p256_verify p256_uncompress p256_valid_public);

# Bit boundaries in the overlapping 32-bit loads and 26-bit limbs.
for my $bit (0 .. 255) {
    my $bytes = "\0" x 32;
    vec($bytes, $bit, 1) = 1;
    is fe_to_bytes(fe_from_bytes($bytes)), $bytes, "round trip bit $bit";
}
my $one = ('0' x 63) . '1';
my $n1 = substr(sc_n_hex(), 0, -1) . '0';
for my $hex ('1', '2', '0123456789abcdef' x 4, $n1) {
    my $x = fe_from_int($hex);
    is unpack('H*', fe_to_bytes(fe_mul($x, fe_inv($x)))), $one, 'field inverse';
    my $a = sc_from_hex($hex);
    is sc_to_hex(sc_mul($a, sc_inv($a))), $one, 'scalar inverse';
}

# With Q = G the public joint multiplication must equal (u1 + u2)G.
# Exercise zero, cancellation, negative digits and carry beyond bit 255.
my $g = [map { to_mont($_) } @{p256_pubkey('1')}];
for my $pair (['0','0'], ['1','0'], ['0','1'], ['1',$n1], ['1','1f'],
              ['1f','10'], ['f0' x 32, 'aa' x 32], [$n1, $n1]) {
    my ($u1,$u2) = map { sc_from_hex($_) } @$pair;
    my $pt = Disperl::Voice::Dave::P256::_verify_sum($u1,$u2,$g);
    my $expected = Disperl::Voice::Dave::P256::_mul_g(sc_to_hex(sc_add($u1,$u2)));
    is_deeply Disperl::Voice::Dave::P256::_jac_to_affine($pt), $expected, "joint multiplication @$pair";
}

# x = n+3 is a rare valid second representative of r=3. With hash=0,
# r=s=3 the verifier computes 0*G + 1*Q. No private key is needed.
my $q = p256_uncompress(pack 'H*', '04' .
    'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632554' .
    '484f0c0fda434ef0a808458914f328715d7a545e198ac7eee31dffe861b5d23f');
ok p256_valid_public($q), 'point with x=n+3 is on curve';
ok p256_verify("\0" x 32, '3', '3', $q), 'projective test accepts r+n';
ok !p256_verify("\0" x 32, '4', '4', $q), 'wrong x rejected';
ok !p256_verify("\0" x 32, '3', '3', [$q->[0],fe_from_int('0')]), 'off-curve point rejected';
ok !Disperl::Voice::Dave::P256::_verify_x(undef, sc_from_hex('3')), 'infinity rejected';
done_testing;
