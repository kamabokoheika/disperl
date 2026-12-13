package Disperl::Voice::Dave::Field256;
use strict;
use warnings;

our $VERSION = '0.2.0';

use Exporter 'import';
use Config;
our @EXPORT_OK = qw(fe_from_bytes fe_to_bytes fe_from_int fe_add fe_sub fe_mul fe_sq
                    fe_inv fe_neg fe_is_zero fe_cmp fe_copy fe_p fe_reduce
                    mont_mul mont_sqr to_mont from_mont fe_mul_mont fe_inv_mont make_mont
                    limbs_to_bytes bytes_to_limbs);

# P-256 の素体演算（Pure Perl、core モジュールのみ、BigInt 不使用）。
#
# 表現: 26bit リム x 10 本の配列リファレンス（リトルエンディアン）。
# 乗算はモンゴメリ乗算。64bit 経路では途中の列和に符号付き整数を使う。
#   p = 2^256 - 2^224 + 2^192 + 2^96 - 1

# 整数が 64bit 未満の Perl（32bit ビルド）では、展開した整数コードの代わりに
# 浮動小数点（2^53 まで厳密）で計算する経路を使う。DISPERL_FORCE_32BIT=1 で強制できる（テスト用）。
my $FAST = ($Config{ivsize} >= 8 && !$ENV{DISPERL_FORCE_32BIT}) ? 1 : 0;

my $BITS = 26;
my $S    = 10;
my $MASK = (1 << $BITS) - 1;

my @P = (67108863, 67108863, 67108863, 262143, 0, 0, 0, 1024, 67043328, 4194303);

# 2^260 mod p（キャリーを畳むのに使う）
my @C256 = (16, 0, 0, 62914560, 67108863, 67108863, 67108863, 67092479, 1048575, 0);

# モンゴメリ定数（R = 2^260）
my $N0 = 0x1;                  # -p^-1 mod 2^26
my @R2 = (768, 0, 66060288, 67108863, 67108859, 67108799,
          67108863, 66584575, 16777215, 1);
my @ONE = (1, (0) x 9);

sub fe_p { return [@P] }

# ---------------------------------------------------------------- バイト変換

# 26*i のバイト内オフセットは 0,2,4,6 のいずれか。各リムは常に
# 32bit 以内に収まる。最後のリムだけ 1 バイトのゼロ拡張が必要。
my $LIMB_FORMAT = join '', map { '@' . (($_ * $BITS) >> 3) . 'V' } 0 .. $S - 1;

sub bytes_to_limbs {
    my ($bytes) = @_;
    die "expected 32 bytes\n" unless defined $bytes && length($bytes) == 32;

    my @words = unpack($LIMB_FORMAT, scalar(reverse $bytes) . "\0");
    return [map { ($words[$_] >> (($_ * $BITS) & 7)) & $MASK } 0 .. $S - 1];
}

sub limbs_to_bytes {
    my ($limbs) = @_;
    # 10 リムを上位から固定幅で連結し、260bit の下位 256bit を出力する。
    my $bits = join '', map { sprintf '%026b', ($limbs->[$_] // 0) & $MASK } reverse 0 .. $S - 1;
    return pack('B256', substr($bits, 4));
}

sub fe_from_bytes { return bytes_to_limbs($_[0]) }

sub fe_from_int {
    my ($hex) = @_;
    $hex =~ s/^0x//;
    $hex = '0' x (64 - length $hex) . $hex if length $hex < 64;
    $hex = substr($hex, -64) if length $hex > 64;
    return bytes_to_limbs(pack 'H*', $hex);
}

sub fe_copy { return [ map { $_ // 0 } @{ $_[0] } ] }

# ---------------------------------------------------------------- 還元

sub _carry {
    my ($r) = @_;

    for my $round (1 .. 4) {
        my $carry = 0;
        for my $i (0 .. $S - 1) {
            my $x = $r->[$i] + $carry;
            $carry = $x >> $BITS;
            $r->[$i] = $x - ($carry << $BITS);
        }
        last unless $carry;
        $r->[$_] += $carry * $C256[$_] for 0 .. $S - 1;
    }
    return $r;
}

sub _sub_p {
    my ($r) = @_;

    for (1 .. 3) {
        my $ge = 1;
        MATCH: for (my $i = $S - 1; $i >= 0; $i--) {
            if ($r->[$i] < $P[$i]) { $ge = 0; last MATCH }
            last MATCH if $r->[$i] > $P[$i];
        }
        last unless $ge;
        my $borrow = 0;
        for my $i (0 .. $S - 1) {
            my $x = $r->[$i] - $P[$i] - $borrow;
            if ($x < 0) { $x += 1 << $BITS; $borrow = 1 } else { $borrow = 0 }
            $r->[$i] = $x;
        }
    }
    return $r;
}

sub fe_reduce {
    my ($a) = @_;

    my @v = map { $_ // 0 } @$a;
    splice @v, $S if @v > $S;
    if (@v < $S) { $v[$_] = 0 for @v .. $S - 1 }

    $v[$_] += 2 * $P[$_] for 0 .. $S - 1;

    _carry(\@v);
    _sub_p(\@v);
    return \@v;
}

# ---------------------------------------------------------------- モンゴメリ乗算

# 32bit 整数の Perl 用。ビット演算は 2^32 を超える値を切り捨てるため使わず、
# 2 の冪の掛け算（厳密）と int() で繰り上がりを取る。各ステップの値は 2^53 未満。
# CIOS 法を展開したコードを生成する。2 乗は乗算で代用する。
sub _make_mont_float {
    my ($mod, $n0, $c256, $sub_mod, $carry) = @_;
    my @m = @$mod;
    my $INV  = '1.490116119384765625e-08';    # 2^-26（厳密）
    my $BASE = 1 << $BITS;

    my $code = 'sub { my ($pa, $pb) = @_;';
    $code .= 'my (' . join(',', map { "\$a$_" } 0 .. 9) . ') = @$pa;';
    $code .= 'my (' . join(',', map { "\$b$_" } 0 .. 9) . ') = @$pb;';
    $code .= 'my (' . join(',', map { "\$t$_" } 0 .. 10) . ') = (0) x 11; my ($x, $c, $m, $t11);';

    for my $i (0 .. 9) {
        $code .= "{ my \$bi = \$b$i; \$c = 0;";
        for my $j (0 .. 9) {
            $code .= "\$x = \$t$j + \$a$j*\$bi + \$c; \$c = int(\$x*$INV); \$t$j = \$x - \$c*$BASE;";
        }
        $code .= "\$x = \$t10 + \$c; \$c = int(\$x*$INV); \$t10 = \$x - \$c*$BASE; \$t11 = \$c;";

        $code .= "\$x = \$t0*$n0; \$m = \$x - int(\$x*$INV)*$BASE;";
        $code .= "\$x = \$t0 + \$m*$m[0]; \$c = int(\$x*$INV);";
        for my $j (1 .. 9) {
            my $pj = $m[$j] ? "+\$m*$m[$j]" : '';
            $code .= "\$x = \$t$j$pj + \$c; \$c = int(\$x*$INV); \$t" . ($j - 1) . " = \$x - \$c*$BASE;";
        }
        $code .= "\$x = \$t10 + \$c; \$c = int(\$x*$INV); \$t9 = \$x - \$c*$BASE; \$t10 = \$t11 + \$c; }";
    }

    $code .= 'my $r = [' . join(',', map { "\$t$_" } 0 .. 9) . '];';
    $code .= 'if ($t10) { $r->[$_] += $t10 * $c256->[$_] for 0 .. 9; $carry->($r); $sub_mod->($r) }';
    $code .= "elsif (\$t9 >= $m[9]) { \$sub_mod->(\$r) }";
    $code .= 'return $r; }';

    my $f = eval $code;
    die "make_mont(float): $@" unless $f;
    return ($f, sub { $f->($_[0], $_[0]) });
}

# 法ごとに展開した乗算 / 2 乗のコードを生成する（Scalar.pm も同じ生成器を使う）。
# 乗算と還元を下位列から同時に行う。各列は 26bit 同士の積が最大 20 個と
# 前列のキャリーで、絶対値は 2^57 未満。use integer の範囲に収まる。
sub make_mont {
    my ($mod, $n0, $c256, $sub_mod, $carry) = @_;
    return _make_mont_float(@_) unless $FAST;
    my @m = @$mod;
    # P-256 の素体だけは p = -1 + 2^96 + 2^192 - 2^224 + 2^256
    # の符号付き表現を使う。ゼロの係数は生成時に除外できる。
    my $sparse_p = $mod == \@P;
    my @coeff = $sparse_p ? (-1, 0, 0, 1 << 18, 0, 0, 0, 1 << 10, -(1 << 16), 1 << 22) : @m;

    my $build = sub {
        my ($sqr) = @_;
        my $code = 'use integer; sub { my ($pa' . ($sqr ? '' : ', $pb') . ') = @_;';
        $code .= 'my (' . join(',', map { "\$a$_" } 0 .. 9) . ') = @$pa;';
        $code .= 'my (' . join(',', map { "\$b$_" } 0 .. 9) . ') = @$pb;' unless $sqr;

        for my $k (0 .. 18) {
            my $e;
            if ($sqr) {
                my @x = map { "\$a$_*\$a" . ($k - $_) } grep { $k - $_ > $_ && $k - $_ <= 9 } 0 .. 9;
                $e = @x ? '2*(' . join('+', @x) . ')' : '';
                if (!($k & 1)) { my $h = $k / 2; $e .= ($e ? '+' : '') . "\$a$h*\$a$h" }
            } else {
                $e = join '+', map { "\$a$_*\$b" . ($k - $_) } grep { $k - $_ >= 0 && $k - $_ <= 9 } 0 .. 9;
            }
            # u_i は i 列目を 0 にするための法の倍数。既に確定した
            # u_i * mod[k-i] を直接この列に足し、中間配列の更新を省く。
            for my $j (1 .. 9) {
                my $i = $k - $j;
                next if $i < 0 || $i > 9 || !$coeff[$j];
                $e .= "+\$u$i*$coeff[$j]";
            }
            if ($k) {
                my $i = $k - 1;
                # p の最下位係数は -1。算術右シフトで (c_i-u_i)/B を得る。
                my $prev = $i < 10 && !$sparse_p ? "(\$c$i+\$u$i*$coeff[0])" : "\$c$i";
                $e .= "+($prev >> $BITS)";
            }
            $code .= "my \$c$k = $e;";
            if ($k < 10) {
                my $u = $n0 == 1 ? "\$c$k" : "((\$c$k & $MASK)*$n0)";
                $code .= "my \$u$k = $u & $MASK;";
            }
        }
        $code .= "my \$c19 = \$c18 >> $BITS; my \$t = \$c19 >> $BITS;";
        $code .= 'my $r = [' . join(',', map { "\$c$_ & $MASK" } 10 .. 19) . '];';
        $code .= 'if ($t) { $r->[$_] += $t * $c256->[$_] for 0 .. 9; $carry->($r); $sub_mod->($r) }';
        $code .= "elsif (\$c19 >= $m[9]) { \$sub_mod->(\$r) }";
        $code .= 'return $r; }';

        my $f = eval $code;
        die "make_mont: $@" unless $f;
        return $f;
    };
    return ($build->(0), $build->(1));
}

my ($MUL, $SQR) = make_mont(\@P, $N0, \@C256, \&_sub_p, \&_carry);

# mont_mul(a,b) = a*b*R^-1 mod p。結果は p 未満。
# 生成済み関数を直接公開し、点演算の内側でラッパーを呼ばない。
*mont_mul = $MUL;
*mont_sqr = $SQR;
*fe_mul_mont = $MUL;

sub to_mont   { return mont_mul($_[0], \@R2) }
sub from_mont { return mont_mul($_[0], \@ONE) }

# ---------------------------------------------------------------- 基本演算

sub fe_to_bytes {
    my ($a) = @_;

    my @v = map { $_ // 0 } @{ $a };
    splice @v, $S if @v > $S;
    if (@v < $S) { $v[$_] = 0 for @v .. $S - 1 }

    my $carry = 0;
    for my $i (0 .. $S - 1) {
        my $x = $v[$i] + $carry;
        $carry = $x >> $BITS;
        $v[$i] = $x - ($carry << $BITS);
    }
    return limbs_to_bytes([ @v[0 .. $S - 1] ]);
}

sub _fe_add_slow {
    my ($a, $b) = @_;

    my @r;
    my $c = 0;
    for my $i (0 .. $S - 1) {
        my $x = $a->[$i] + $b->[$i] + $c;
        $r[$i] = $x & $MASK;
        $c = $x >> $BITS;
    }
    for (1 .. 2) {
        last unless $c;
        my $c2 = 0;
        for my $i (0 .. $S - 1) {
            my $x = $r[$i] + $c * $C256[$i] + $c2;
            $r[$i] = $x & $MASK;
            $c2 = $x >> $BITS;
        }
        $c = $c2;
    }
    _sub_p(\@r);
    return \@r;
}

# p 未満の正規化済みリム同士なら桁あふれしないので、展開した高速経路を使う。
# 各リムを 1 度だけ読み、直前の和（差）の上位部を次へ渡す。
# 結果配列の構築時にマスクする。補正時も同じ桁順で ±p を適用。
sub _make_addsub {
    my ($op) = @_;
    my $add = $op eq '+';
    my (@first, @adjust);
    for my $i (0 .. 9) {
        my $carry = $i ? " + (\$v >> $BITS)" : '';
        my $adj = $add ? -$P[$i] : $P[$i];
        push @first, "(\$v = \$a->[$i] $op \$b->[$i]$carry) & $MASK";
        push @adjust, "(\$v = \$r->[$i] + $adj$carry) & $MASK";
    }
    my $code = 'use integer; sub { my ($a,$b) = @_; my $v; my $r = ['
             . join(',', @first) . '];';
    if ($add) {
        $code .= "return _fe_add_slow(\$a,\$b) if \$v > $MASK;";
        $code .= "return \$r if \$v < $P[9];";
        # 境界と非正規入力は全桁比較する。通常は p を一度引くだけでよい。
        $code .= "return _sub_p(\$r) if \$v == $P[9] || \$v >= " . (2*$P[9]) . ';';
    } else {
        $code .= "return \$r unless \$v >> $BITS;";
    }
    $code .= 'return [' . join(',', @adjust) . ']; }';
    return eval($code) || die "field $op: $@";
}
*fe_add = _make_addsub('+');
*fe_sub = _make_addsub('-');

sub fe_neg {
    my ($a) = @_;
    my @z = (0) x $S;
    return fe_sub(\@z, $a);
}

sub fe_mul {
    my ($a, $b) = @_;
    return $MUL->($a, to_mont($b));    # a * (bR) * R^-1 = a*b
}

sub fe_sq { return fe_mul($_[0], $_[0]) }

sub fe_is_zero {
    my ($a) = @_;
    my $r = fe_reduce($a);
    for my $v (@$r) { return 0 if $v; }
    return 1;
}

# 生のリム値をそのまま比較する（減算して 0 になる値同士を区別するため）
sub fe_cmp {
    my ($a, $b) = @_;
    for (my $i = $S - 1; $i >= 0; $i--) {
        my $x = $a->[$i] // 0;
        my $y = $b->[$i] // 0;
        return -1 if $x < $y;
        return 1  if $x > $y;
    }
    return 0;
}

# x^(2^n) * y。指数は公開定数だけで決まり入力値には依存しない。
sub _square_mul {
    my ($x, $n, $y) = @_;
    $x = $SQR->($x) for 1 .. $n;
    return $MUL->($x, $y);
}

# Fermat の逆元 a^(p-2)。x_k = a^(2^k-1) を共有し 255 回の二乗と 13 回の乗算。
sub fe_inv_mont {
    my ($a) = @_;
    my $x2  = _square_mul($a,    1, $a);
    my $x3  = _square_mul($x2,   1, $a);
    my $x6  = _square_mul($x3,   3, $x3);
    my $x12 = _square_mul($x6,   6, $x6);
    my $x15 = _square_mul($x12,  3, $x3);
    my $x30 = _square_mul($x15, 15, $x15);
    my $x31 = _square_mul($x30,  1, $a);
    my $x32 = _square_mul($x31,  1, $a);
    # p-2 = ffffffff 00000001 00000000 00000000 00000000 ffffffff ffffffff fffffffd
    my $r = _square_mul($x32, 32, $a);
    $r = _square_mul($r, 128, $x32);
    $r = _square_mul($r, 32, $x32);
    $r = _square_mul($r, 30, $x30);
    return _square_mul($r, 2, $a);
}

# 通常形式の逆元
sub fe_inv {
    my ($a) = @_;
    return [ map { 0 } 0 .. $S - 1 ] if fe_is_zero($a);
    return from_mont(fe_inv_mont(to_mont(fe_reduce($a))));
}

1;

__END__

=head1 NAME

Disperl::Voice::Dave::Field256 - P-256 の素体演算（Pure Perl）

=head1 DESCRIPTION

26bit リム 10 本で 256bit を表現する。乗算はモンゴメリ乗算（CIOS 法）。
外部モジュールは使わない（core のみ）。BigInt も使わない。

=cut
