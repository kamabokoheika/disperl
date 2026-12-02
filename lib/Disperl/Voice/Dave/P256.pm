package Disperl::Voice::Dave::P256;
use strict;
use warnings;

our $VERSION = '0.2.0';

use Exporter 'import';
use Digest::SHA qw(sha256);
use Disperl::Voice::Dave::Util qw(random_bytes);

use Disperl::Voice::Dave::Field256 qw(
    fe_from_int fe_to_bytes fe_add fe_sub fe_mul fe_sq fe_inv fe_inv_mont fe_neg
    fe_is_zero fe_cmp mont_mul to_mont from_mont fe_mul_mont fe_p bytes_to_limbs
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

my $GX = fe_from_int('6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296');
my $GY = fe_from_int('4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5');

# 曲線: y^2 = x^3 - 3x + b
my $B = fe_from_int('5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b');

# 群の位数 n（16 進）
my $N_HEX = 'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551';

# ---------------------------------------------------------------- 定数（起動時に 1 回だけ変換）
# fe_from_int / to_mont は 1ms 級なので、点演算のループ内では絶対に呼ばない。
my $M_ONE   = to_mont(fe_from_int('1'));    # Jacobian の Z=1
my $G_MONT  = [ to_mont($GX), to_mont($GY) ];    # G（アフィン、モンゴメリ）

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

    my $y2 = fe_mul_mont($y, $y);                                   # gamma
    my $z2 = fe_mul_mont($z, $z);                                   # delta
    my $m  = fe_mul_mont(fe_sub($x, $z2), fe_add($x, $z2));
    $m     = fe_add(fe_add($m, $m), $m);                            # alpha = 3m
    my $s  = fe_mul_mont($x, $y2);                                  # beta
    $s     = fe_add($s, $s);
    my $s4 = fe_add($s, $s);                                        # 4beta
    my $x3 = fe_sub(fe_mul_mont($m, $m), fe_add($s4, $s4));         # alpha^2 - 8beta
    my $e8 = fe_mul_mont($y2, $y2);
    $e8    = fe_add($e8, $e8);
    $e8    = fe_add($e8, $e8);
    $e8    = fe_add($e8, $e8);                                      # 8gamma^2
    my $y3 = fe_sub(fe_mul_mont($m, fe_sub($s4, $x3)), $e8);
    my $z3 = fe_sub(fe_sub(fe_mul_mont(fe_add($y, $z), fe_add($y, $z)), $y2), $z2);

    return [$x3, $y3, $z3];
}

sub _jac_add {
    my ($p, $q) = @_;
    return $q unless defined $p;
    return $p unless defined $q;

    my ($x1, $y1, $z1) = @$p;
    my ($x2, $y2, $z2) = @$q;

    my $z1z1 = fe_mul_mont($z1, $z1);
    my $z2z2 = fe_mul_mont($z2, $z2);
    my $u1   = fe_mul_mont($x1, $z2z2);
    my $u2   = fe_mul_mont($x2, $z1z1);
    my $s1   = fe_mul_mont($y1, fe_mul_mont($z2, $z2z2));
    my $s2   = fe_mul_mont($y2, fe_mul_mont($z1, $z1z1));

    my $h = fe_sub($u2, $u1);
    my $r = fe_sub($s2, $s1);

    return _jac_double($p) if _is_zero_limbs($h) && _is_zero_limbs($r);
    return undef if _is_zero_limbs($h);

    my $h2   = fe_mul_mont($h, $h);
    my $h3   = fe_mul_mont($h, $h2);
    my $u1h2 = fe_mul_mont($u1, $h2);

    my $x3 = fe_sub(fe_sub(fe_mul_mont($r, $r), $h3), fe_add($u1h2, $u1h2));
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

    my $z1z1 = fe_mul_mont($z1, $z1);
    my $u2   = fe_mul_mont($x2, $z1z1);
    my $s2   = fe_mul_mont($y2, fe_mul_mont($z1, $z1z1));
    my $h    = fe_sub($u2, $x1);
    my $r    = fe_sub($s2, $y1);

    return _jac_double($p) if _is_zero_limbs($h) && _is_zero_limbs($r);
    return undef if _is_zero_limbs($h);

    my $h2   = fe_mul_mont($h, $h);
    my $h3   = fe_mul_mont($h2, $h);
    my $u1h2 = fe_mul_mont($x1, $h2);

    my $x3 = fe_sub(fe_sub(fe_mul_mont($r, $r), $h3), fe_add($u1h2, $u1h2));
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
    my $zi2 = fe_mul_mont($zi, $zi);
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
        my $zi2 = fe_mul_mont($zi, $zi);
        my $zi3 = fe_mul_mont($zi2, $zi);
        $out[$i] = [ fe_mul_mont($pts->[$i][0], $zi2), fe_mul_mont($pts->[$i][1], $zi3) ];
    }
    return \@out;
}

# ---------------------------------------------------------------- 固定ベース k*G（COMB）

# t=5 桁の COMB。d=52（5*52 = 260 >= 256）。
#   T[a] = Σ_{j=0..4} a_j * 2^(52j) * G   （a は 1..31、a_j はそのビット）
# k*G は 52 回の 2 倍 + 約 50 回の混合加算で求まる。
# 前計算は 31 点だけなので起動時コストが小さく、テーブルはプロセス内メモリのみ
# （公開値。ファイルにも書かない、fork もしない）。
my $COMB_T = 5;
my $COMB_D = 52;
my $comb_table;

sub _comb_table {
    return $comb_table if $comb_table;

    # S[j] = 2^(52j) * G（Jacobian）
    my @s;
    $s[0] = [ $G_MONT->[0], $G_MONT->[1], $M_ONE ];
    for my $j (1 .. $COMB_T - 1) {
        my $p = $s[ $j - 1 ];
        $p = _jac_double($p) for 1 .. $COMB_D;
        $s[$j] = $p;
    }

    # T[a] = T[a - lowbit] + S[log2(lowbit)]
    my @t;
    for my $a (1 .. (1 << $COMB_T) - 1) {
        my $low = $a & -$a;
        my $j   = 0;
        $j++ while !(($low >> $j) & 1);
        $t[$a] = $a == $low ? $s[$j] : _jac_add($t[ $a - $low ], $s[$j]);
    }

    $comb_table = _batch_affine([ @t[ 1 .. (1 << $COMB_T) - 1 ] ]);
    return $comb_table;
}

# 16 進スカラー → ビット配列（下位ビットが先頭、長さ 256）
sub _hex_bits {
    my ($hex) = @_;
    $hex = '0' x (64 - length $hex) . $hex if length $hex < 64;
    $hex = substr($hex, -64) if length $hex > 64;
    my $str = join '', map { sprintf '%04b', hex $_ } split //, $hex;
    return [ reverse split //, $str ];
}

# 固定ベース k*G。返り値はモンゴメリ形式のアフィン点。
sub _mul_g {
    my ($k_hex) = @_;

    my $bit = _hex_bits($k_hex);
    return undef unless grep { $_ } @$bit;

    my $tbl = _comb_table;
    my $acc;
    for (my $i = $COMB_D - 1; $i >= 0; $i--) {
        $acc = _jac_double($acc) if defined $acc;
        my $a = 0;
        my $b = 1;
        for my $j (0 .. $COMB_T - 1) {
            $a |= $b if $bit->[ $i + $COMB_D * $j ];
            $b <<= 1;
        }
        next unless $a;
        $acc = _jac_add_affine($acc, $tbl->[ $a - 1 ]);
    }
    return _jac_to_affine($acc);
}

# 任意点のスカラー倍（可変ベース。ECDH 用）。返り値はモンゴメリ形式のアフィン点。
# 4bit 窓（1P..15P の 15 点を前計算）で倍点を 256 回 + 加算 64 回にする。
sub _scalar_mul {
    my ($k_hex, $point) = @_;

    my $bit = _hex_bits($k_hex);
    return undef unless grep { $_ } @$bit;

    my $base = [ $point->[0], $point->[1], $M_ONE ];
    my @pts  = ($base);
    push @pts, _jac_add($pts[-1], $base) for 1 .. 14;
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
    return _jac_to_affine($acc);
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
    my $q = _scalar_mul($priv_hex, $p_mont);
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

        my $r = sc_reduce(sc_from_hex(unpack 'H*', fe_to_bytes(from_mont($q->[0]))));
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

    my $e = sc_from_hex(unpack 'H*', $msg_hash);
    my $w  = sc_inv($s);
    my $u1 = sc_mul($e, $w);
    my $u2 = sc_mul($r, $w);

    my $q_mont = [ to_mont($pub_point->[0]), to_mont($pub_point->[1]) ];

    my $p1 = _mul_g(sc_to_hex($u1));            # 固定ベース
    my $p2 = _scalar_mul(sc_to_hex($u2), $q_mont);
    return 0 unless $p1 || $p2;

    my $sum = _jac_add(
        $p1 ? [ $p1->[0], $p1->[1], $M_ONE ] : undef,
        $p2 ? [ $p2->[0], $p2->[1], $M_ONE ] : undef,
    );
    my $aff = _jac_to_affine($sum);
    return 0 unless $aff;

    my $x = sc_reduce(sc_from_hex(unpack 'H*', fe_to_bytes(from_mont($aff->[0]))));
    return sc_cmp($x, $r) == 0 ? 1 : 0;
}

1;

__END__

=head1 NAME

Disperl::Voice::Dave::P256 - NIST P-256（ECDH / 点演算）

=head1 DESCRIPTION

体演算に Disperl::Voice::Dave::Field256（Pure Perl）を使う。
座標は内部でモンゴメリ形式で保持する。k*G は 5 桁 COMB（31 点の前計算、
プロセス内メモリのみ）で求める。署名・検証は
Disperl::Voice::Dave::Scalar を読み込むと有効になる。

=cut
