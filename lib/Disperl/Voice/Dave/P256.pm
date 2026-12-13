package Disperl::Voice::Dave::P256;
use strict;
use warnings;

our $VERSION = '0.2.0';

use Exporter 'import';
use Digest::SHA qw(sha256);
use Disperl::Voice::Dave::Util qw(random_bytes);

use Disperl::Voice::Dave::Field256 qw(
    fe_from_int fe_to_bytes fe_add fe_sub fe_mul fe_sq fe_inv fe_inv_mont fe_neg
    fe_is_zero fe_cmp mont_mul mont_sqr to_mont from_mont fe_mul_mont fe_p bytes_to_limbs
);
use Disperl::Voice::Dave::Scalar qw(
    sc_from_hex sc_to_hex sc_add sc_sub sc_mul sc_inv sc_is_zero sc_cmp sc_reduce
    sc_random sc_n_hex sc_from_bytes
);

our @EXPORT_OK = qw(p256_keygen p256_pubkey p256_ecdh p256_sign p256_verify
                    p256_serialize p256_uncompress p256_valid_public os2ip_mod_n
                    fe_to_bytes);

# NIST P-256（secp256r1）。MLS ciphersuite 2 の KEM / 署名用。
# 体演算は Disperl::Voice::Dave::Field256（Pure Perl、BigInt 不使用）。
# 座標はモンゴメリ形式で保持し、入出力で変換する。

# 曲線: y^2 = x^3 - 3x + b
my $B = fe_from_int('5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b');

# 群の位数 n（16 進）
my $N = fe_from_int(sc_n_hex());
my $P_MINUS_N = fe_sub(fe_p(), $N);

# ---------------------------------------------------------------- 定数（起動時に 1 回だけ変換）
# fe_from_int / to_mont は 1ms 級なので、点演算のループ内では絶対に呼ばない。
my $M_ONE   = to_mont(fe_from_int('1'));    # Jacobian の Z=1

# ---------------------------------------------------------------- 点演算（モンゴメリ形式）

# Jacobian: [X, Y, Z]（すべてモンゴメリ形式）。無限遠点は undef。
# アフィン座標は (X/Z^2, Y/Z^3)。

# ゼロ判定。乗算・加減算の結果は常に p 未満の正規化済みリムなので、
# fe_reduce を伴う fe_is_zero は使わない（数倍速い）。
sub _is_zero_limbs {
    my ($a) = @_;
    for my $i (0 .. 9) {
        return 0 if $a->[$i];
    }
    return 1;
}

# a = -3 用の dbl-2001-b。小定数倍は fe_add の連鎖で行う（mont_mul より安い）。
sub _jac_double {
    my ($p) = @_;
    return undef unless defined $p;
    my ($x, $y, $z) = @$p;
    return undef if _is_zero_limbs($y);

    my $y2 = mont_sqr($y);                                          # gamma
    my $z2 = mont_sqr($z);                                          # delta
    my $m  = fe_mul_mont(fe_sub($x, $z2), fe_add($x, $z2));
    $m     = fe_add(fe_add($m, $m), $m);                            # alpha = 3m
    my $g2 = fe_add($y2, $y2);
    my $s  = fe_mul_mont($x, $g2);                                  # 2beta
    my $s4 = fe_add($s, $s);                                        # 4beta
    my $x3 = fe_sub(mont_sqr($m), fe_add($s4, $s4));                # alpha^2 - 8beta
    my $e4 = mont_sqr($g2);                                         # 4gamma^2
    my $y3 = fe_sub(fe_mul_mont($m, fe_sub($s4, $x3)), fe_add($e4, $e4));
    my $yz = fe_mul_mont($y, $z);
    my $z3 = fe_add($yz, $yz);                                      # 2YZ

    return [$x3, $y3, $z3];
}

sub _jac_add {
    my ($p, $q) = @_;
    return $q unless defined $p;
    return $p unless defined $q;

    my ($x1, $y1, $z1) = @$p;
    my ($x2, $y2, $z2) = @$q;

    my $z1z1 = mont_sqr($z1);
    my $z2z2 = mont_sqr($z2);
    my $u1   = fe_mul_mont($x1, $z2z2);
    my $u2   = fe_mul_mont($x2, $z1z1);
    my $s1   = fe_mul_mont($y1, fe_mul_mont($z2, $z2z2));
    my $s2   = fe_mul_mont($y2, fe_mul_mont($z1, $z1z1));

    my $h = fe_sub($u2, $u1);
    my $r = fe_sub($s2, $s1);

    return _jac_double($p) if _is_zero_limbs($h) && _is_zero_limbs($r);
    return undef if _is_zero_limbs($h);

    my $h2   = mont_sqr($h);
    my $h3   = fe_mul_mont($h, $h2);
    my $u1h2 = fe_mul_mont($u1, $h2);

    my $x3 = fe_sub(fe_sub(mont_sqr($r), $h3), fe_add($u1h2, $u1h2));
    my $y3 = fe_sub(fe_mul_mont($r, fe_sub($u1h2, $x3)), fe_mul_mont($s1, $h3));
    my $z3 = fe_mul_mont(fe_mul_mont($z1, $z2), $h);

    return [$x3, $y3, $z3];
}

# 混合加算: p は Jacobian、q はアフィン（Z=1）。汎用の _jac_add より乗算が 1 回少ない。
sub _jac_add_affine {
    my ($p, $q) = @_;
    return [ $q->[0], $q->[1], $M_ONE ] unless defined $p;

    my ($x1, $y1, $z1) = @$p;
    my ($x2, $y2) = @$q;

    my $z1z1 = mont_sqr($z1);
    my $u2   = fe_mul_mont($x2, $z1z1);
    my $s2   = fe_mul_mont($y2, fe_mul_mont($z1, $z1z1));
    my $h    = fe_sub($u2, $x1);
    my $r    = fe_sub($s2, $y1);

    return _jac_double($p) if _is_zero_limbs($h) && _is_zero_limbs($r);
    return undef if _is_zero_limbs($h);

    my $h2   = mont_sqr($h);
    my $h3   = fe_mul_mont($h2, $h);
    my $u1h2 = fe_mul_mont($x1, $h2);

    my $x3 = fe_sub(fe_sub(mont_sqr($r), $h3), fe_add($u1h2, $u1h2));
    my $y3 = fe_sub(fe_mul_mont($r, fe_sub($u1h2, $x3)), fe_mul_mont($y1, $h3));
    my $z3 = fe_mul_mont($z1, $h);

    return [$x3, $y3, $z3];
}

sub _jac_to_affine {
    my ($p) = @_;
    return undef unless defined $p;
    my ($x, $y, $z) = @$p;
    return undef if _is_zero_limbs($z);

    my $zi  = fe_inv_mont($z);
    my $zi2 = mont_sqr($zi);
    my $zi3 = fe_mul_mont($zi2, $zi);
    return [ fe_mul_mont($x, $zi2), fe_mul_mont($y, $zi3) ];
}

# 複数の Jacobian 点を一括でアフィン化する（Montgomery のトリック、逆元は 1 回だけ）。
sub _batch_affine {
    my ($pts) = @_;
    my @prefix;
    my $acc = $M_ONE;
    for my $i (0 .. $#$pts) {
        $prefix[$i] = $acc;
        $acc = fe_mul_mont($acc, $pts->[$i][2]);
    }
    my $inv = fe_inv_mont($acc);
    my @out;
    for (my $i = $#$pts; $i >= 0; $i--) {
        my $zi = fe_mul_mont($inv, $prefix[$i]);
        $inv   = fe_mul_mont($inv, $pts->[$i][2]);
        my $zi2 = mont_sqr($zi);
        my $zi3 = fe_mul_mont($zi2, $zi);
        $out[$i] = [ fe_mul_mont($pts->[$i][0], $zi2), fe_mul_mont($pts->[$i][1], $zi3) ];
    }
    return \@out;
}

# ---------------------------------------------------------------- 固定ベース k*G（COMB）

# 従来の 52 列を 13 列ずつ 4 組に分け、各組の 2^(13*b) を表に含める。
# 公開定数 G の倍点のみ。生成方法は script/gen_p256_comb.pl を参照。
my $comb_table;
sub _comb_table {
    require Disperl::Voice::Dave::P256Comb;
    return $comb_table //= Disperl::Voice::Dave::P256Comb::table();
}

# 16 進スカラー → ビット配列（下位ビットが先頭、長さ 256）
sub _hex_bits {
    my ($hex) = @_;
    $hex = '0' x (64 - length $hex) . $hex if length $hex < 64;
    $hex = substr($hex, -64) if length $hex > 64;
    my $str = join '', map { sprintf '%04b', hex $_ } split //, $hex;
    return [ reverse split //, $str ];
}

# 固定ベース k*G の 1 列。署名検証では Q の倍点列の末尾に合流させる。
sub _comb_add {
    my ($acc, $tbl, $bit, $i) = @_;
    for my $b (0 .. 3) {
        my $a = 0;
        my $offset = $i + 13 * $b;
        for my $j (0 .. 4) {
            $a |= 1 << $j if $bit->[$offset + 52 * $j];
        }
        next unless $a;
        $acc = _jac_add_affine($acc, $tbl->[31 * $b + $a - 1]);
    }
    return $acc;
}

sub _mul_g_jac {
    my ($k_hex) = @_;
    my $bit = _hex_bits($k_hex);
    return undef unless grep { $_ } @$bit;
    my $tbl = _comb_table;
    my $acc;
    for (my $i = 12; $i >= 0; $i--) {
        $acc = _jac_double($acc) if defined $acc;
        $acc = _comb_add($acc, $tbl, $bit, $i);
    }
    return $acc;
}

sub _mul_g { return _jac_to_affine(_mul_g_jac($_[0])) }

# 任意点のスカラー倍（可変ベース。ECDH 用）。返り値は Jacobian 点。
# 4bit 窓（1P..15P の 15 点を前計算）で倍点を 256 回 + 加算 64 回にする。
sub _scalar_mul_jac {
    my ($k_hex, $point) = @_;

    my $bit = _hex_bits($k_hex);
    return undef unless grep { $_ } @$bit;

    my $base = [ $point->[0], $point->[1], $M_ONE ];
    my @pts  = ($base);
    push @pts, _jac_add_affine($pts[-1], $point) for 1 .. 14;
    my $tbl = _batch_affine(\@pts);

    my $acc;
    for (my $d = 63; $d >= 0; $d--) {
        for (1 .. 4) {
            $acc = _jac_double($acc) if defined $acc;
        }
        my $n = 0;
        for my $b (0 .. 3) {
            $n |= (1 << $b) if $bit->[ $d * 4 + $b ];
        }
        next unless $n;
        $acc = _jac_add_affine($acc, $tbl->[ $n - 1 ]);
    }
    return $acc;
}

# 検証専用。公開値 u2 を幅 5 の符号付き奇数桁に分解する。
# 秘密鍵や署名 nonce にはこの可変時間の経路を使わない。
sub _verify_sum {
    my ($u1, $u2, $q) = @_;
    my $bits = _hex_bits(sc_to_hex($u1));
    my $v = _hex_bits(sc_to_hex($u2));
    my @digits;
    my $carry = 0;
    for (my $i = 0; $i < 256 || $carry; ) {
        my $d = ($v->[$i] // 0) + $carry;
        if (!($d & 1)) {
            $carry = $d >> 1;
            ++$i;
            next;
        }
        $d += ($v->[$i + $_] // 0) << $_ for 1 .. 4;
        $carry = $d >> 4;
        $digits[$i] = $d - 32 * $carry;
        $i += 5;
    }
    # Q, 3Q, ..., 15Q のみを前計算し、倍点を G と Q で共有する。
    my @odd = ([@$q, $M_ONE]);
    my $twice = _jac_double($odd[0]);
    push @odd, _jac_add($odd[-1], $twice) for 1 .. 7;
    my $points = _batch_affine(\@odd);
    my $tbl = _comb_table;
    my $acc;
    for (my $i = $#digits > 12 ? $#digits : 12; $i >= 0; --$i) {
        $acc = _jac_double($acc) if defined $acc;
        if (my $d = $digits[$i]) {
            my $pt = $points->[abs($d) >> 1];
            $pt = [$pt->[0], fe_neg($pt->[1])] if $d < 0;
            $acc = _jac_add_affine($acc, $pt);
        }
        $acc = _comb_add($acc, $tbl, $bits, $i) if $i <= 12;
    }
    return $acc;
}

# x mod n = r となる x は r または r+n (p < 2n)。X = x Z^2 を直接
# 比較すればアフィン変換の逆元は不要。r+n >= p の場合は候補にしない。
sub _verify_x {
    my ($point, $r) = @_;
    return 0 unless $point && !_is_zero_limbs($point->[2]);
    return 0 if fe_cmp($r, $N) >= 0;
    my $z2 = mont_sqr($point->[2]);
    return 1 unless fe_cmp($point->[0], fe_mul_mont(to_mont($r), $z2));
    return 0 if fe_cmp($r, $P_MINUS_N) >= 0;
    return fe_cmp($point->[0], fe_mul_mont(to_mont(fe_add($r, $N)), $z2)) == 0 ? 1 : 0;
}

# ---------------------------------------------------------------- 公開 API

# 秘密鍵（32 バイトの 16 進）から公開鍵（0x04||X||Y）
sub p256_pubkey {
    my ($priv_hex) = @_;
    my $q = _mul_g($priv_hex);
    die "invalid private key\n" unless $q;
    return _mont_point_to_plain($q);
}

sub _mont_point_to_plain {
    my ($p) = @_;
    return [ from_mont($p->[0]), from_mont($p->[1]) ];
}

sub p256_serialize {
    my ($point) = @_;
    return "\x04" . fe_to_bytes($point->[0]) . fe_to_bytes($point->[1]);
}

sub p256_uncompress {
    my ($bytes) = @_;
    die "invalid public key encoding\n"
        unless defined $bytes && length($bytes) == 65 && ord(substr($bytes, 0, 1)) == 0x04;
    return [
        bytes_to_fe(substr($bytes, 1, 32)),
        bytes_to_fe(substr($bytes, 33, 32)),
    ];
}

sub bytes_to_fe {
    my ($b) = @_;
    return Disperl::Voice::Dave::Field256::bytes_to_limbs($b);
}

sub p256_ecdh {
    my ($priv_hex, $pub_point) = @_;
    my $p_mont = [ to_mont($pub_point->[0]), to_mont($pub_point->[1]) ];
    my $q = _jac_to_affine(_scalar_mul_jac($priv_hex, $p_mont));
    die "ECDH: point at infinity\n" unless $q;
    return fe_to_bytes(from_mont($q->[0]));
}

sub p256_on_curve {
    my ($point) = @_;
    my ($x, $y) = @$point;
    my $three = fe_from_int('3');
    my $left  = fe_sq($y);
    my $right = fe_add(fe_sub(fe_mul(fe_sq($x), $x), fe_mul($three, $x)), $B);
    return fe_cmp($left, $right) == 0 ? 1 : 0;
}

sub p256_valid_public {
    my ($point) = @_;
    return 0 unless $point && defined $point->[0];
    return p256_on_curve($point);
}

# ランダムな秘密鍵（64 桁 16 進）
sub p256_keygen {
    my $hex = unpack 'H*', random_bytes(32);
    # 0 と n 以上を避ける
    $hex = '1' . ('0' x 63) if $hex !~ /[1-9a-f]/;
    return $hex;
}

# バイト列 → スカラー。n 以上なら undef（RFC 9180 DeriveKeyPair の candidate 検査）
sub os2ip_mod_n {
    my ($bytes) = @_;
    my $v = sc_from_bytes($bytes);
    return undef if sc_cmp($v, sc_from_hex(sc_n_hex())) >= 0;
    return sc_to_hex($v);
}

# ---------------------------------------------------------------- 署名（mod n は別モジュール）

# ECDSA-P256-SHA256 署名。$msg_hash は 32 バイトのハッシュ。
# 返り値は (r, s) の 64 桁 16 進。nonce は毎回ランダム。
sub p256_sign {
    my ($priv_hex, $msg_hash) = @_;

    my $e = sc_from_hex(unpack 'H*', $msg_hash);
    my $d = sc_from_hex($priv_hex);

    while (1) {
        my $k = sc_random();
        next if sc_is_zero($k);

        my $q = _mul_g(sc_to_hex($k));
        next unless $q;

        # 素体とスカラーはどちらも 26bit × 10 リム。バイト列を経由しない。
        my $r = sc_reduce(from_mont($q->[0]));
        next if sc_is_zero($r);

        my $s = sc_mul(sc_inv($k), sc_add($e, sc_mul($d, $r)));
        next if sc_is_zero($s);

        return (sc_to_hex($r), sc_to_hex($s));
    }
}

sub p256_verify {
    my ($msg_hash, $r_hex, $s_hex, $pub_point) = @_;

    my $r = sc_from_hex($r_hex);
    my $s = sc_from_hex($s_hex);
    return 0 if sc_is_zero($r) || sc_is_zero($s);
    # 奇数倍の表は位数 n の曲線上の点についてのみ作る。
    return 0 unless p256_valid_public($pub_point);

    my $e = sc_from_hex(unpack 'H*', $msg_hash);
    my $w  = sc_inv($s);
    my $u1 = sc_mul($e, $w);
    my $u2 = sc_mul($r, $w);

    my $q_mont = [ to_mont($pub_point->[0]), to_mont($pub_point->[1]) ];

    return _verify_x(_verify_sum($u1, $u2, $q_mont), $r);
}

1;

__END__

=head1 NAME

Disperl::Voice::Dave::P256 - NIST P-256（ECDH / 点演算）

=head1 DESCRIPTION

体演算に Disperl::Voice::Dave::Field256（Pure Perl）を使う。
座標は内部でモンゴメリ形式で保持する。k*G は 5 桁 COMB を 4 組に分け、
公開定数 G から事前生成した 124 点を使う。署名・検証は
Disperl::Voice::Dave::Scalar を読み込むと有効になる。

=cut
