use strict;
use warnings;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Disperl::Voice::Dave::Field256 qw(fe_from_int fe_to_bytes fe_add fe_cmp to_mont);
use Disperl::Voice::Dave::P256 qw(p256_pubkey p256_serialize p256_ecdh p256_uncompress);
use Disperl::Voice::Dave::P256Comb ();

# Check every entry, including entries a 256-bit scalar would seldom select.
my $g = p256_uncompress(pack 'H*', '04' .
    '6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296' .
    '4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5');
my $table = Disperl::Voice::Dave::P256Comb::table();
is scalar @$table, 124, 'four groups of 31 public points';
my $one = to_mont(fe_from_int('1'));
my $base = [map {to_mont($_)} @$g];
is_deeply $table->[0], $base, 'first entry is the NIST generator';
my @jac;
for my $b (0 .. 3) {
    for my $a (1 .. 31) {
        my $prev = $a & ($a - 1);
        my $lsb = $a - $prev;
        if ($prev) {
            push @jac, Disperl::Voice::Dave::P256::_jac_add_affine(
                [@{$table->[31*$b + $prev - 1]}, $one], $table->[31*$b + $lsb - 1]);
        } else {
            # In exponent order, the next power of two is 13 doublings away.
            my $idx = $b ? 31*($b-1) + $a - 1 : 93 + ($a >> 1) - 1;
            my $pt = [@$base, $one];
            if ($b || $a > 1) {
                $pt = [@{$table->[$idx]}, $one];
                $pt = Disperl::Voice::Dave::P256::_jac_double($pt) for 1 .. 13;
            }
            push @jac, $pt;
        }
    }
}
is_deeply Disperl::Voice::Dave::P256::_batch_affine(\@jac), $table, 'COMB recurrence for all points';

my $n = 'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551';
for my $invalid ('0', $n) {
    eval { p256_pubkey($invalid) };
    like $@, qr/invalid private key/, 'point at infinity rejected';
}
for my $k ('8' . ('0' x 63), 'a5' x 32, substr($n, 0, -1) . '0') {
    is fe_to_bytes(p256_pubkey($k)->[0]), p256_ecdh($k, $g), 'fixed and variable base agree';
}
my $max = fe_from_int('f' x 64);
my $folded = fe_from_int('fffffffeffffffffffffffffffffffff000000000000000000000000');
is fe_cmp(fe_add($max, $max), fe_add($folded, $folded)), 0, 'sum above 2p still reduced';
done_testing;
