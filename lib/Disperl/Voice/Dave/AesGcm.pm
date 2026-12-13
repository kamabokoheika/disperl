package Disperl::Voice::Dave::AesGcm;
use strict;
use warnings;
use Disperl::UInt64 qw(NATIVE_U64 add_u32);

# 整数が 64bit 未満の Perl（32bit ビルド）では GHASH を 32bit 語 4 つで計算する。
# DISPERL_FORCE_32BIT=1 で強制できる（テスト用）。
my $WIDE = NATIVE_U64;

our $VERSION = '0.2.0';

use Exporter 'import';
our @EXPORT_OK = qw(aes128_gcm_encrypt aes128_gcm_decrypt aes128_gcm_encrypt_oneshot
                    aes128_gcm_decrypt_oneshot aes128_encrypt_block);

# 依存モジュールなしの AES-128-GCM（DAVE のメディア暗号）。
# - AES-128: 単ブロックは T テーブル、CTR は行ごとのバイト列で一括処理
# - GCM:     GHASH はキーごとに事前計算したテーブル（メディアキーはキャッシュ）
#            HPKE など単発の鍵にはビットごとの oneshot 版を使う

# ---------------------------------------------------------------- AES tables

my @SBOX = (
    0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,
    0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,
    0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,
    0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,
    0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,
    0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,
    0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,
    0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,
    0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,
    0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,
    0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,
    0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,
    0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,
    0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,
    0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,
    0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16,
);

sub _xtime {
    my ($v) = @_;
    return (($v << 1) ^ 0x1b) & 0xff if $v & 0x80;
    return ($v << 1) & 0xff;
}

my (@T0, @T1, @T2, @T3);
for my $i (0 .. 255) {
    my $s  = $SBOX[$i];
    my $s2 = _xtime($s);
    my $s3 = $s2 ^ $s;
    $T0[$i] = ($s2 << 24) | ($s << 16) | ($s << 8) | $s3;
    $T1[$i] = ($s3 << 24) | ($s2 << 16) | ($s << 8) | $s;
    $T2[$i] = ($s << 24) | ($s3 << 16) | ($s2 << 8) | $s;
    $T3[$i] = ($s << 24) | ($s << 16) | ($s3 << 8) | $s2;
}

sub _sub_word {
    my ($t) = @_;
    return (($SBOX[($t >> 24) & 0xff] << 24)
          | ($SBOX[($t >> 16) & 0xff] << 16)
          | ($SBOX[($t >> 8) & 0xff] << 8)
          | $SBOX[$t & 0xff]);
}

sub _expand_key {
    my ($key) = @_;
    die "key must be 16 bytes\n" unless length $key == 16;

    my @rk = unpack('N4', $key);
    my $rcon = 1;
    while (@rk < 44) {
        my $t = $rk[-1];
        if (@rk % 4 == 0) {
            $t = (($t << 8) | ($t >> 24)) & 0xffffffff;    # RotWord（左回転）
            $t = _sub_word($t);
            $t ^= ($rcon << 24);
            $rcon = _xtime($rcon);
        }
        $t ^= $rk[-4];
        push @rk, $t;
    }
    return \@rk;
}

# ------------------------------------------------- AES コア（展開済みコード生成）
# 10 ラウンドをループなし・配列確保なしのコードとして起動時に生成する。
# ラウンド鍵は k0..k43 のレキシカル変数に取り出して使う。

my $KEYS = 'my (' . join(',', map { "\$k$_" } 0 .. 43) . ') = @{$_[0]};';
my $DECL = 'my ($t0,$t1,$t2,$t3,$o0,$o1,$o2,$o3);';

# 1 ラウンド分（$src 系列 → $dst 系列）。偶奇で s/t を入れ替えるので代入コピーが要らない。
sub _round_code {
    my ($r, $src, $dst) = @_;
    my $b = $r * 4;
    my $code = '';
    for my $c (0 .. 3) {
        my @s = map { '$' . $src . (($c + $_) & 3) } 0 .. 3;
        $code .= "\$$dst$c = \$T0[$s[0] >> 24] ^ \$T1[($s[1] >> 16) & 255]"
               . " ^ \$T2[($s[2] >> 8) & 255] ^ \$T3[$s[3] & 255] ^ \$k" . ($b + $c) . ";\n";
    }
    return $code;
}

# $first..9 ラウンド + 最終ラウンド。ラウンド r の入力は奇数 r なら s、偶数 r なら t、
# 9 ラウンド目の出力は t なので、最終ラウンドは t を読む。
sub _rounds_code {
    my ($first) = @_;
    my $code = '';
    for my $r ($first .. 9) {
        $code .= $r % 2 ? _round_code($r, 's', 't') : _round_code($r, 't', 's');
    }
    for my $c (0 .. 3) {
        my @s = map { '$t' . (($c + $_) & 3) } 0 .. 3;
        $code .= "\$o$c = ((\$SBOX[$s[0] >> 24] << 24) | (\$SBOX[($s[1] >> 16) & 255] << 16)"
               . " | (\$SBOX[($s[2] >> 8) & 255] << 8) | \$SBOX[$s[3] & 255]) ^ \$k" . (40 + $c) . ";\n";
    }
    return $code;
}

# 1 ブロック暗号化（$rk は _expand_key の結果）
eval 'sub aes128_encrypt_block {
    # 32bit 語の XOR / テーブル引きだけなので use integer で IV 演算に寄せる
    use integer;
    ' . $KEYS . '
    my ($s0,$s1,$s2,$s3) = unpack("N4", $_[1]);
    $s0 ^= $k0; $s1 ^= $k1; $s2 ^= $k2; $s3 ^= $k3;
    ' . $DECL . '
    ' . _rounds_code(1) . '
    return pack("N4", $o0, $o1, $o2, $o3);
} 1' or die $@;

# CTR: ブロックごとにキーストリームを組み立て、最後に平文と 1 回だけ XOR する。
# カウンタブロックは下位 4 バイトしか変わらないので、
#   - 第 1 ラウンドのうちカウンタに依存しない項は事前計算（$p0..$p3）
#   - カウンタの上位 3 バイトに依存する項は 256 ブロックごとにだけ再計算（$t1..$t3）
#   - 同じ区間内で第 1 ラウンドの出力のうち変わるのは t0 だけ。
#     第 2 ラウンドも t1..t3 由来の 3 項と鍵を列ごとにまとめておく。
my $CTR_ROUND1 = '
    my $p0 = $T0[$c0 >> 24] ^ $T1[($c1 >> 16) & 255] ^ $T2[($c2 >> 8) & 255] ^ $k4;
    my $p1 = $T0[$c1 >> 24] ^ $T1[($c2 >> 16) & 255] ^ $T3[$c0 & 255] ^ $k5;
    my $p2 = $T0[$c2 >> 24] ^ $T2[($c0 >> 8) & 255] ^ $T3[$c1 & 255] ^ $k6;
    my $p3 = $T1[($c0 >> 16) & 255] ^ $T2[($c1 >> 8) & 255] ^ $T3[$c2 & 255] ^ $k7;
    my ($q0, $q1, $q2, $q3);
    my $hi = -16777216;';  # 32bit の算術右シフトでは 0xffffffxx >> 8 が -1 になる
my $CTR_LOOP_HEAD = '
        $ctr = ($ctr + 1) & 0xffffffff;
        $s3 = $ctr ^ $k3;
        if (($ctr >> 8) != $hi) {
            $hi = $ctr >> 8;
            $t1 = $p1 ^ $T2[($s3 >> 8) & 255];
            $t2 = $p2 ^ $T1[($s3 >> 16) & 255];
            $t3 = $p3 ^ $T0[$s3 >> 24];
            $q0 = $T1[($t1 >> 16) & 255] ^ $T2[($t2 >> 8) & 255] ^ $T3[$t3 & 255] ^ $k8;
            $q1 = $T0[$t1 >> 24] ^ $T1[($t2 >> 16) & 255] ^ $T2[($t3 >> 8) & 255] ^ $k9;
            $q2 = $T0[$t2 >> 24] ^ $T1[($t3 >> 16) & 255] ^ $T3[$t1 & 255] ^ $k10;
            $q3 = $T0[$t3 >> 24] ^ $T2[($t1 >> 8) & 255] ^ $T3[$t2 & 255] ^ $k11;
        }
        $t0 = $p0 ^ $T3[$s3 & 255];
        $s0 = $q0 ^ $T0[$t0 >> 24];
        $s1 = $q1 ^ $T3[$t0 & 255];
        $s2 = $q2 ^ $T2[($t0 >> 8) & 255];
        $s3 = $q3 ^ $T1[($t0 >> 16) & 255];';

eval 'sub _ctr_scalar {
    use integer;    # aes128_encrypt_block と同じ理由（値は 32bit にマスク済み）
    ' . $KEYS . '
    my ($j0, $data) = @_[1, 2];
    my $len = length $data;
    return "" unless $len;
    my ($n0, $n1, $n2, $ctr) = unpack("N4", $j0);
    my ($c0, $c1, $c2) = ($n0 ^ $k0, $n1 ^ $k1, $n2 ^ $k2);
    my $nblk = ($len + 15) >> 4;
    my ($s0, $s1, $s2, $s3);
    ' . $DECL . $CTR_ROUND1 . '
    my $ks = "";
    for (my $i = 0; $i < $nblk; $i++) {
        # SP 800-38D: データの最初のカウンタブロックは inc32(J0)
        ' . $CTR_LOOP_HEAD . '
        ' . _rounds_code(3) . '
        $ks .= pack("N4", $o0, $o1, $o2, $o3);
    }
    # 末尾の半端はキーストリーム側で切る（XOR は 1 回で済ませる）
    substr($ks, $len) = "" if length($ks) > $len;
    return $data ^ $ks;
} 1' or die $@;

# CTR の複数ブロックを並列に扱う。行 r は列 c ごとに w ブロック分を並べた
# 4*w バイトの文字列。位置 c*w+i がブロック i の AES 状態 [r,c] に対応する。
# tr/// は定数表だけから生成し、鍵・入力データをコードに埋め込まない。
sub _byte_map {
    return 'tr/\\x00-\\xff/' . join('', map { sprintf '\\x%02x', $_ } @_) . '/';
}
my $sub_bytes = _byte_map(@SBOX);
my $mul2 = _byte_map(map { _xtime($_) } 0 .. 255);
my $shift_rows = '
    $a =~ ' . $sub_bytes . '; $b =~ ' . $sub_bytes . ';
    $c =~ ' . $sub_bytes . '; $d =~ ' . $sub_bytes . ';
    $b .= substr($b, 0, $w, "");
    $c .= substr($c, 0, 2*$w, "");
    $d .= substr($d, 0, 3*$w, "");';

eval 'sub _aes_rows {
    my ($k, $w, $order, $a, $b, $c, $d) = @_;
    $a ^= $k->[0]; $b ^= $k->[1]; $c ^= $k->[2]; $d ^= $k->[3];
    for (my $r = 4; $r < 40; $r += 4) {
        ' . $shift_rows . '
        # MixColumns: a の出力 = a XOR (a XOR b XOR c XOR d) XOR 2*(a XOR b)。
        my $t = $a ^ $b ^ $c ^ $d;
        my $ab = $a ^ $b; $ab =~ ' . $mul2 . ';
        my $bc = $b ^ $c; $bc =~ ' . $mul2 . ';
        my $cd = $c ^ $d; $cd =~ ' . $mul2 . ';
        my $da = $d ^ $a; $da =~ ' . $mul2 . ';
        $a ^= $ab ^ $t ^ $k->[$r];
        $b ^= $bc ^ $t ^ $k->[$r+1];
        $c ^= $cd ^ $t ^ $k->[$r+2];
        $d ^= $da ^ $t ^ $k->[$r+3];
    }
    ' . $shift_rows . '
    my @bytes = unpack("C*", ($a ^ $k->[40]) . ($b ^ $k->[41])
                            . ($c ^ $k->[42]) . ($d ^ $k->[43]));
    return pack("C*", @bytes[@$order]);
} 1' or die $@;

# w は 8,16,32,64,128 のみ。鍵は既存の GCM コンテキストと同時に破棄する。
my %row_order;
sub _row_keys {
    my ($rk, $w) = @_;
    $row_order{$w} //= [map {
        my $i = $_;
        map { (($_ & 3) * 4 + ($_ >> 2)) * $w + $i } 0 .. 15
    } 0 .. $w - 1];
    my @k = unpack('a1' x 176, pack('N44', @$rk));
    return [map {
        my $i = ($_ >> 2) * 16 + ($_ & 3);
        ($k[$i] x $w) . ($k[$i+4] x $w) . ($k[$i+8] x $w) . ($k[$i+12] x $w)
    } 0 .. 43];
}

my $low_bytes = pack('C*', 0 .. 255);
sub _ctr_xor {
    my ($rk, $j0, $data, $cache, $mask) = @_;
    my $len = length $data;
    # 短い入力は従来の単ブロック処理の方が安い。
    if ($len <= 48 || length($j0) != 16) {
        $$mask = aes128_encrypt_block($rk, $j0) if $mask;
        return _ctr_scalar($rk, $j0, $data);
    }
    $cache //= {};
    my @n = unpack('a1' x 12, $j0);
    my $ctr = unpack('N', substr($j0, 12));
    my $blocks = ($len + 15) >> 4;
    # 暗号化ではタグ用 E(J0) も同時に生成。復号は認証後、inc32(J0) から。
    if ($mask) { ++$blocks }
    else { $ctr = add_u32($ctr, 1) }
    my $ks = '';
    while ($blocks > 0) {
        my $w = 8;
        $w *= 2 while $w < $blocks && $w < 128;
        my $k = $cache->{$w} //= _row_keys($rk, $w);
        my @last;
        if (($ctr & 255) + $w <= 256) {
            @last = map { $_ x $w } unpack('a1a1a1', pack('N', $ctr));
            push @last, substr($low_bytes, $ctr & 255, $w);
        } else {
            # 下位バイトが桁上がりするバッチのみ、カウンタ全体を転置する。
            my $all = pack('N*', map { add_u32($ctr, $_) } 0 .. $w - 1);
            @last = map { my $r = $_; join '', map { substr($all, 4*$_ + $r, 1) } 0 .. $w - 1 } 0 .. 3;
        }
        $ks .= _aes_rows($k, $w, $row_order{$w}, map {
            ($n[$_] x $w) . ($n[$_+4] x $w) . ($n[$_+8] x $w) . $last[$_]
        } 0 .. 3);
        $ctr = add_u32($ctr, $w);
        $blocks -= $w;
    }
    $$mask = substr($ks, 0, 16, '') if $mask;
    return $data ^ substr($ks, 0, $len);
}

# ---------------------------------------------------------------- GHASH

# GF(2^128) のビット順は NIST SP 800-38D どおり（bit 0 = 先頭バイトの MSB）。
# 128bit 値は (hi, lo) の 64bit 整数 2 つで持つ。1 ビット右シフト = x 倍（R = 0xe1 || 0^15）。
my $POLY = $WIDE ? 0xe1 << 56 : 0;

sub _shr1 {
    my ($h, $l) = @_;
    my $c = $l & 1;
    $l = ($l >> 1) | (($h & 1) << 63);
    $h >>= 1;
    $h ^= $POLY if $c;
    return ($h, $l);
}

# ビットごとの GF(2^128) 乗算（oneshot 用）
sub _gf_mul {
    my ($x, $y) = @_;
    my ($xh, $xl) = unpack 'Q>2', $x;
    my ($vh, $vl) = unpack 'Q>2', $y;
    my ($zh, $zl) = (0, 0);
    for my $i (0 .. 127) {
        my $bit = $i < 64 ? ($xh >> (63 - $i)) & 1 : ($xl >> (127 - $i)) & 1;
        if ($bit) { $zh ^= $vh; $zl ^= $vl; }
        my $c = $vl & 1;
        $vl = ($vl >> 1) | (($vh & 1) << 63);
        $vh >>= 1;
        $vh ^= $POLY if $c;
    }
    return pack 'Q>2', $zh, $zl;
}

# 16 バイトの文字列のまま XOR し、各バイト位置の表引きは 1 回で済ませる。
sub ghash_tables {
    my ($hstr) = @_;
    my $fmt = $WIDE ? 'Q>2' : 'N4';
    my @v = unpack($fmt, $hstr);
    my @rows;
    for (1 .. 16) {
        my @basis;
        for (1 .. 8) {
            push @basis, pack($fmt, @v);
            @v = _shr1(@v);
        }
        # 下位ビットから組み立てる。既存の 2^i 個すべてに次の基底を
        # XOR した列を追加すれば、添字 2^i .. 2^(i+1)-1 が一括で埋まる。
        my $row = "\0" x 16;
        for my $i (0 .. 7) {
            $row .= $row ^ ($basis[7 - $i] x (1 << $i));
        }
        push @rows, [unpack('(a16)*', $row)];
    }
    return \@rows;
}

# Y = (Y XOR X)·H。全 128bit を一括で扱うため整数幅に依存しない。
eval 'sub _ghash_blocks {
    my ($tables, $data) = @_;
    my (' . join(',', map { "\$a$_" } 0 .. 15) . ') = @$tables;
    my $y = "\0" x 16;
    for (my $i = 0; $i < length($data); $i += 16) {
        my (' . join(',', map { "\$i$_" } 0 .. 15) . ') = unpack("C16", $y ^ substr($data, $i, 16));
        $y = ' . join(' ^ ', map { "\$a$_\->[\$i$_]" } 0 .. 15) . ';
    }
    return $y;
} 1' or die $@;

sub _pad16 {
    my ($n) = @_;
    my $mod = $n % 16;
    return $mod ? "\x00" x (16 - $mod) : '';
}

sub _be64 {
    my ($n) = @_;
    my $hi = int($n / 4294967296);
    return pack 'NN', $hi, $n - $hi * 4294967296;
}

sub _ghash_input {
    my ($aad, $ct) = @_;
    my $alen = length $aad;
    my $clen = length $ct;
    # AAD なし（DAVE のメディアフレーム）は長さブロック 1 個と連結を省く
    return $ct . _pad16($clen) . "\x00" x 8 . _be64($clen * 8) if $alen == 0;
    return $aad . _pad16($alen) . $ct . _pad16($clen)
         . _be64($alen * 8) . _be64($clen * 8);
}

sub ghash_data {
    my ($tables, $aad, $ct) = @_;
    return _ghash_blocks($tables, _ghash_input($aad, $ct));
}

sub ghash_data_oneshot {
    my ($h, $aad, $ct) = @_;
    my $y = "\x00" x 16;
    my $data = _ghash_input($aad, $ct);
    for (my $off = 0; $off < length($data); $off += 16) {
        $y = _gf_mul($y ^ substr($data, $off, 16), $h);
    }
    return $y;
}

# ---------------------------------------------------------------- GHASH（32bit 整数用）

# 基底の生成とビット単位の乗算のみ、32bit 語 4 つ (w0 が上位) に切り替える。
unless ($WIDE) {
    no warnings 'redefine';
    my $POLY32 = 0xe1000000;

    *_shr1 = sub {
        my ($w0, $w1, $w2, $w3) = @_;
        my $c = $w3 & 1;
        $w3 = ($w3 >> 1) | (($w2 & 1) << 31);
        $w2 = ($w2 >> 1) | (($w1 & 1) << 31);
        $w1 = ($w1 >> 1) | (($w0 & 1) << 31);
        $w0 >>= 1;
        $w0 ^= $POLY32 if $c;
        return ($w0, $w1, $w2, $w3);
    };

    *_gf_mul = sub {
        my ($x, $y) = @_;
        my @x = unpack 'N4', $x;
        my @v = unpack 'N4', $y;
        my @z = (0, 0, 0, 0);
        for my $i (0 .. 127) {
            if (($x[$i >> 5] >> (31 - ($i & 31))) & 1) {
                $z[$_] ^= $v[$_] for 0 .. 3;
            }
            @v = _shr1(@v);
        }
        return pack 'N4', @z;
    };

}

# ---------------------------------------------------------------- GCM seal / open

# メディアキーなど繰り返し使う鍵用。ラウンド鍵と GHASH テーブルを鍵ごとに
# キャッシュする（メモリのみ）。行形式の鍵もこの上限に従う。
our $CTX_CACHE_MAX = 32;

my %CTX;
my @CTX_LRU;

sub _ctx_for {
    my ($key) = @_;
    my $ctx = $CTX{$key};
    return $ctx if $ctx;

    my $rk = _expand_key($key);
    my $t  = ghash_tables(aes128_encrypt_block($rk, "\x00" x 16));
    $ctx = $CTX{$key} = [$rk, $t, {}];
    push @CTX_LRU, $key;
    delete $CTX{ shift @CTX_LRU } while @CTX_LRU > $CTX_CACHE_MAX;
    return $ctx;
}

sub _tag {
    my ($ctx, $j0, $aad, $ct) = @_;
    return aes128_encrypt_block($ctx->[0], $j0) ^ ghash_data($ctx->[1], $aad, $ct);
}

sub _seal {
    my ($ctx, $j0, $plaintext, $aad) = @_;
    my $mask;
    my $ct = _ctr_xor($ctx->[0], $j0, $plaintext, $ctx->[2], \$mask);
    return ($ct, $mask ^ ghash_data($ctx->[1], $aad, $ct));
}

sub aes128_gcm_encrypt {
    my ($key, $nonce12, $plaintext, $aad) = @_;
    $aad = '' unless defined $aad;
    die "nonce must be 12 bytes\n" unless length $nonce12 == 12;

    my $ctx = _ctx_for($key);
    my $j0  = $nonce12 . "\x00\x00\x00\x01";
    return _seal($ctx, $j0, $plaintext, $aad);
}

sub aes128_gcm_decrypt {
    my ($key, $nonce12, $ct, $aad, $tag) = @_;
    $aad = '' unless defined $aad;
    die "nonce must be 12 bytes\n" unless length $nonce12 == 12;

    my $ctx = _ctx_for($key);
    my $j0  = $nonce12 . "\x00\x00\x00\x01";
    die "GCM tag mismatch\n" unless _tag($ctx, $j0, $aad, $ct) eq $tag;
    return _ctr_xor($ctx->[0], $j0, $ct, $ctx->[2]);
}

# HPKE / DAVE メディアフレーム用。鍵ごとの GHASH テーブルをキャッシュして使う
# （単発の鍵でもテーブル構築は 1 回だけ。メモリのみ、ディスクには書かない）
# $tag_len を渡すとタグを切り詰める（DAVE は 8 バイト）
sub aes128_gcm_encrypt_oneshot {
    my ($key, $nonce12, $plaintext, $aad, $tag_len) = @_;
    $aad = '' unless defined $aad;

    my $ctx = _ctx_for($key);
    my $j0  = $nonce12 . "\x00\x00\x00\x01";
    my ($ct, $tag) = _seal($ctx, $j0, $plaintext, $aad);

    return ($ct, substr($tag, 0, $tag_len // 16));
}

sub aes128_gcm_decrypt_oneshot {
    my ($key, $nonce12, $ct, $aad, $tag) = @_;
    $aad = '' unless defined $aad;

    my $ctx = _ctx_for($key);
    my $j0  = $nonce12 . "\x00\x00\x00\x01";
    my $s = _tag($ctx, $j0, $aad, $ct);
    die "GCM tag mismatch\n" unless substr($s, 0, length $tag) eq $tag;

    return _ctr_xor($ctx->[0], $j0, $ct, $ctx->[2]);
}

1;

__END__

=head1 NAME

Disperl::Voice::Dave::AesGcm - 依存モジュールなしの AES-128-GCM

=head1 SYNOPSIS

    use Disperl::Voice::Dave::AesGcm;

    my ($ct, $tag) = aes128_gcm_encrypt($key, $nonce12, $pt, $aad);
    my $pt = aes128_gcm_decrypt($key, $nonce12, $ct, $aad, $tag);

    # HPKE など単発の鍵には oneshot 版
    my ($ct, $tag) = aes128_gcm_encrypt_oneshot($key, $nonce12, $pt, $aad);

=head1 DESCRIPTION

DAVE プロトコルのメディア暗号（NIST SP 800-38D の GCM）。
NIST のテストベクタで検証（t/dave_crypto.t）。

=cut

