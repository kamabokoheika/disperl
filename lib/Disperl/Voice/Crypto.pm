package Disperl::Voice::Crypto;
use strict;
use warnings;

our $VERSION = '0.2.0';

use Exporter 'import';
use Disperl::UInt64 qw(NATIVE_U64);

our @EXPORT_OK = qw(
    chacha20_block chacha20_xor hchacha20 poly1305
    aead_chacha20poly1305_ietf_encrypt aead_chacha20poly1305_ietf_decrypt
    aead_xchacha20poly1305_ietf_encrypt aead_xchacha20poly1305_ietf_decrypt
);

# 依存モジュールなしの XChaCha20-Poly1305 実装。
# Discord 音声（voice gateway v8 / aead_xchacha20_poly1305_rtpsize）用。
#
# - ChaCha20 / HChaCha20: RFC 8439 / draft-irtf-cfrg-xchacha。ダブルラウンドを展開した
#   コードを起動時に 1 回だけ組み立てる（per-block の関数呼び出しと配列操作を無くす）
# - Poly1305: RFC 8439。64bit Perl は 26bit × 5、32bit Perl は 10bit × 13。
# - すべて pure Perl。CPU はそこそこ使うが 20ms フレームなら十分間に合う

# ---------------------------------------------------------------- ChaCha20 コア

# use integer の積が下位 64bit を保つ環境だけ、乗算で語を複製する。
# 最上位ビットが立つ積を変数で試す（定数畳み込みを避ける）。
my $DUP_WORD = do {
    use integer;
    my $v = 0x80000001;
    NATIVE_U64
        && ((($v * 4294967297) >> 16) & 0xffffffff) == 0x00018000;
};

# 1 クォーターラウンド（4 ステップ = 加算 → XOR → 回転）。
# 変数は $x0..$x15 に固定されているので、ループも配列も使わない。
sub _qr_code {
    my ($a, $b, $c, $d) = @_;
    my $code = '';
    # 更新した d をそのまま c に加算し、2 ステップを 1 文にまとめる。
    for my $pair ([16, 12], [8, 7]) {
        my ($rd, $rb) = @$pair;
        my $d_expr = _step_code($a, "\$x$b", $d, $rd);
        $code .= _step_code($c, "($d_expr)", $b, $rb) . ";\n";
    }
    return $code;
}

sub _step_code {
    my ($i, $addend, $k, $rot) = @_;
    my $shift = 32 - $rot;
    if ($DUP_WORD) {
        # u * (2^32 + 1) = u || u。右シフト後の下位 32bit が ROTL(u, rot)。
        # 符号拡張は上位にしか影響しない。加算・XOR の下位も上位に依存
        # しないため、次の乗算直前と最終出力だけマスクすればよい。
        my $u = "((\$x$k ^ (\$x$i += $addend)) & 0xffffffff)";
        return "\$x$k = ($u * 4294967297) >> $shift";
    }
    my $sum = "(\$x$i = (\$x$i + $addend) & 0xffffffff)";
    # use integer の 32bit 算術右シフトでは符号拡張を取り除く。
    my $mask = (1 << $rot) - 1;
    return "\$x$k = (((\$t = \$x$k ^ $sum) << $rot) | ((\$t >> $shift) & $mask)) & 0xffffffff";
}

# 列ラウンド 4 本 + 対角ラウンド 4 本
my @QR = ([0, 4, 8, 12], [1, 5, 9, 13], [2, 6, 10, 14], [3, 7, 11, 15],
          [0, 5, 10, 15], [1, 6, 11, 12], [2, 7, 8, 13], [3, 4, 9, 14]);

sub _rounds_code {
    my $code = '';
    $code .= _qr_code(@$_) for @QR;
    # 同じ命令列を再利用し、生成するコードを 1/10 に抑える。
    return "for (1 .. 10) {\n$code}\n";
}

# 初期 state（$x0..$x15 へのロード）。$cb はこのブロックのカウンタ。
my @SIGMA = (0x61707865, 0x3320646e, 0x79622d32, 0x6b206574);    # "expand 32-byte k"
my $INIT_STATE = join('', map { "\$x$_ = " . sprintf('0x%08x', $SIGMA[$_]) . ';' } 0 .. 3) . "\n"
    . join('', map { "\$x$_ = \$k" . ($_ - 4) . ';' } 4 .. 11) . "\n"
    . "\$x12 = \$cb; \$x13 = \$n0; \$x14 = \$n1; \$x15 = \$n2;\n";

# 出力（状態 + 初期値）。加算して 32bit に切り詰めてから LE 直列化する。
my @ADDEND = ((map { sprintf('0x%08x', $_) } @SIGMA),
              (map { "\$k" . ($_ - 4) } 4 .. 11),
              '$cb', '$n0', '$n1', '$n2');
my $FINAL_PACK = 'pack("V16", '
    . join(', ', map { "(\$x$_ + $ADDEND[$_]) & 0xffffffff" } 0 .. 15) . ')';

# ChaCha20 ブロック関数（RFC 8439 §2.3）。64 バイトを返す。
eval 'sub chacha20_block {
    # 乗算・シフトをネイティブ整数で行い、出力時に下位 32bit に切り詰める。
    use integer;
    my ($key, $counter, $nonce) = @_;
    die "key must be 32 bytes\n" unless defined $key && length $key == 32;
    die "nonce must be 12 bytes\n" unless defined $nonce && length $nonce == 12;
    my ($k0, $k1, $k2, $k3, $k4, $k5, $k6, $k7) = unpack("V8", $key);
    my ($n0, $n1, $n2) = unpack("V3", $nonce);
    my $cb = $counter & 0xffffffff;
    my ($x0, $x1, $x2, $x3, $x4, $x5, $x6, $x7,
        $x8, $x9, $x10, $x11, $x12, $x13, $x14, $x15);
    my $t;
    ' . $INIT_STATE . '
    ' . _rounds_code() . '
    return ' . $FINAL_PACK . ';
} 1' or die $@;

# 任意長のデータをカウンタ $counter から鍵ストリームで XOR する。
# ブロックごとに関数を呼ばず、鍵と nonce のロードも 1 回だけ。
eval 'sub _chacha_xor {
    use integer;    # chacha20_block と同じ理由
    my ($key, $counter, $nonce, $data) = @_;
    my ($k0, $k1, $k2, $k3, $k4, $k5, $k6, $k7) = unpack("V8", $key);
    my ($n0, $n1, $n2) = unpack("V3", $nonce);
    my $c = $counter & 0xffffffff;
    my $len = length $data;
    my ($x0, $x1, $x2, $x3, $x4, $x5, $x6, $x7,
        $x8, $x9, $x10, $x11, $x12, $x13, $x14, $x15);
    my $t;
    my $ks = "";
    for (my $off = 0; $off < $len; $off += 64) {
        my $cb = $c;
        $c = ($c + 1) & 0xffffffff;
        ' . $INIT_STATE . '
        ' . _rounds_code() . '
        $ks .= ' . $FINAL_PACK . ';
    }
    substr($ks, $len) = "" if length($ks) > $len;
    return $data ^ $ks;
} 1' or die $@;

# ChaCha20 暗号（RFC 8439 §2.4。32bit カウンタ + 12 バイト nonce）。
sub chacha20_xor {
    my ($key, $counter, $nonce, $data) = @_;
    return '' unless length $data;    # 旧実装も空入力ではブロック関数を呼ばない
    die "key must be 32 bytes\n" unless defined $key && length $key == 32;
    die "nonce must be 12 bytes\n" unless defined $nonce && length $nonce == 12;
    return _chacha_xor($key, $counter, $nonce, $data);
}

# HChaCha20（draft-irtf-cfrg-xchacha §2.2）。XChaCha20 のサブキー導出用。
eval 'sub hchacha20 {
    use integer;
    my ($key, $nonce16) = @_;
    die "key must be 32 bytes\n" unless defined $key && length $key == 32;
    die "nonce must be 16 bytes\n" unless defined $nonce16 && length $nonce16 == 16;
    my ($k0, $k1, $k2, $k3, $k4, $k5, $k6, $k7) = unpack("V8", $key);
    my ($n0, $n1, $n2, $n3) = unpack("V4", $nonce16);
    my ($x0, $x1, $x2, $x3, $x4, $x5, $x6, $x7,
        $x8, $x9, $x10, $x11, $x12, $x13, $x14, $x15);
    my $t;
    $x0 = 0x61707865; $x1 = 0x3320646e; $x2 = 0x79622d32; $x3 = 0x6b206574;
    ' . join('', map { "\$x$_ = \$k" . ($_ - 4) . ';' } 4 .. 11) . '
    $x12 = $n0; $x13 = $n1; $x14 = $n2; $x15 = $n3;
    ' . _rounds_code() . '
    # 初期 state は加算しない。先頭 4 ワードと末尾 4 ワードを LE 直列化して返す
    return pack("V8", $x0 & 0xffffffff, $x1 & 0xffffffff, $x2 & 0xffffffff, $x3 & 0xffffffff,
                      $x12 & 0xffffffff, $x13 & 0xffffffff, $x14 & 0xffffffff, $x15 & 0xffffffff);
} 1' or die $@;

# ---------------------------------------------------------------- Poly1305

# 32bit 用。各リムはビット位置 0,2,4,6 から始まり 16bit 読めば足りる。
my $LIMBS10 = join '', map { '@' . (($_ * 10) >> 3) . 'v' } 0 .. 12;
sub _limbs10 {
    my @v = unpack($LIMBS10, $_[0]);
    return map { ($v[$_] >> (($_ * 10) & 7)) & 1023 } 0 .. 12;
}

# 32bit 経路だけで積和を展開する。式は固定の添字のみから作り、鍵や
# メッセージは埋め込まない。2^130 = 5 mod p なので上位項だけ 5 倍する。
my $mul10;
unless (NATIVE_U64) {
    my $code = 'use integer; sub { my (' . join(',', map { "\$a$_" } 0 .. 12) . ') = @{$_[0]};'
             . 'my (' . join(',', map { "\$r$_" } 0 .. 12) . ') = @{$_[1]};';
    my @cols;
    for my $k (0 .. 12) {
        my @lo = map { "\$a$_*\$r" . ($k - $_) } 0 .. $k;
        my @hi = map { "\$a$_*\$r" . (13 + $k - $_) } $k + 1 .. 12;
        push @lo, '5*(' . join('+', @hi) . ')' if @hi;
        push @cols, join('+', @lo);
    }
    $mul10 = eval($code . 'return (' . join(',', @cols) . '); }') or die $@;
}

sub _poly1305_32 {
    use integer;
    my ($key, $msg) = @_;
    my $r = substr($key, 0, 16) & pack('V4', 0x0fffffff, (0x0ffffffc) x 3);
    my @r = _limbs10($r . "\0");
    my @h = (0) x 13;
    for (my $off = 0; $off < length($msg); $off += 16) {
        my @m = _limbs10(pack('a17', substr($msg, $off, 16) . "\1"));
        # 列和は 13 * 2048 * 1024 * 5 < 2^28。
        $h[$_] += $m[$_] for 0 .. 12;
        my @d = $mul10->(\@h, \@r);
        # 一巡目の桁上がりを 5 倍して戻し、二巡目以降の繰り上がりは最大 1。
        my $carry = 0;
        for (1 .. 3) {
            for my $i (0 .. 12) {
                my $v = $d[$i] + $carry;
                $d[$i] = $v & 1023;
                $carry = $v >> 10;
            }
            $carry *= 5;
        }
        @h = @d;
    }
    # h+5 が 130bit を超えれば h-p に置き換える。
    my @g;
    my $c = 5;
    for my $v (@h) {
        $c += $v;
        push @g, $c & 1023;
        $c >>= 10;
    }
    @h = @g if $c;
    my ($bits, $buf, $carry) = (0, 0, 0);
    my @out;
    for my $pad (unpack('x16C16', $key)) {
        if ($bits < 8) {
            $buf |= shift(@h) << $bits;
            $bits += 10;
        }
        $carry += ($buf & 255) + $pad;
        push @out, $carry & 255;
        $carry >>= 8;
        $buf >>= 8;
        $bits -= 8;
    }
    return pack('C16', @out);
}

# RFC 8439 §2.5。16 バイトのタグを返す。
# h / r を 26bit リム x 5 本で持つ。ブロックごとの _acc/_mul 呼び出しは展開して
# リムをレキシカル変数のまま回す（14 引数の call/return を無くす）。
sub poly1305 {
    # 26bit リムの積は最大 ~1.3e15 で IV に収まる。負値も >> も出てこない
    use integer;
    my ($key, $msg) = @_;

    die "key must be 32 bytes (r 16 + pad 16)\n" unless defined $key && length $key == 32;

    return _poly1305_32($key, $msg) unless NATIVE_U64;

    # r = clamp(key[0..16]): 各ワードの上位 2bit を落とす（RFC 8439 §2.5）
    my @t = unpack('V4', $key);
    $t[0] &= 0x0fffffff;
    $t[1] &= 0x0ffffffc;
    $t[2] &= 0x0ffffffc;
    $t[3] &= 0x0ffffffc;
    my $r0 = $t[0] & 0x3ffffff;
    my $r1 = (($t[0] >> 26) | ($t[1] <<  6)) & 0x3ffffff;
    my $r2 = (($t[1] >> 20) | ($t[2] << 12)) & 0x3ffffff;
    my $r3 = (($t[2] >> 14) | ($t[3] << 18)) & 0x3ffffff;
    my $r4 = $t[3] >> 8;
    my $s1 = $r1 * 5;
    my $s2 = $r2 * 5;
    my $s3 = $r3 * 5;
    my $s4 = $r4 * 5;

    my @pad = unpack('V4', substr($key, 16, 16));

    my ($h0, $h1, $h2, $h3, $h4) = (0, 0, 0, 0, 0);

    my $len   = length $msg;
    my $nfull = $len >> 4;
    my $rem   = $len & 15;

    # 16 バイト境界のブロックはワード 4 本ずつ一括で取り出す
    my @w = unpack('V*', $msg);
    # unpack は端数ブロックの先頭 4 の倍数バイトも含むので落とす
    splice(@w, $nfull * 4) if $rem;
    if ($rem) {
        # 端数ブロック: msg || 0x01 || 0x00...
        my $tail = substr($msg, $nfull * 16) . "\x01";
        $tail .= "\x00" x (16 - length $tail) if length $tail < 16;
        push @w, unpack('V4', $tail);
    }

    my $hibit  = 1;              # 2^128 の位置（端数ブロックだけ 0）
    my $nw     = @w;
    my $tailat = $nfull * 4;
    for (my $i = 0; $i < $nw; $i += 4) {
        $hibit = 0 if $rem && $i == $tailat;

        my $w0 = $w[$i];
        my $w1 = $w[$i + 1];
        my $w2 = $w[$i + 2];
        my $w3 = $w[$i + 3];

        $h0 +=  $w0                      & 0x3ffffff;
        $h1 += (($w0 >> 26) | ($w1 <<  6)) & 0x3ffffff;
        $h2 += (($w1 >> 20) | ($w2 << 12)) & 0x3ffffff;
        $h3 += (($w2 >> 14) | ($w3 << 18)) & 0x3ffffff;
        $h4 += (($w3 >>  8) | ($hibit << 24));

        my $d0 = $h0 * $r0 + $h1 * $s4 + $h2 * $s3 + $h3 * $s2 + $h4 * $s1;
        my $d1 = $h0 * $r1 + $h1 * $r0 + $h2 * $s4 + $h3 * $s3 + $h4 * $s2;
        my $d2 = $h0 * $r2 + $h1 * $r1 + $h2 * $r0 + $h3 * $s4 + $h4 * $s3;
        my $d3 = $h0 * $r3 + $h1 * $r2 + $h2 * $r1 + $h3 * $r0 + $h4 * $s4;
        my $d4 = $h0 * $r4 + $h1 * $r3 + $h2 * $r2 + $h3 * $r1 + $h4 * $r0;

        my $c = $d0 >> 26; $h0 = $d0 & 0x3ffffff;
        $d1 += $c; $c = $d1 >> 26; $h1 = $d1 & 0x3ffffff;
        $d2 += $c; $c = $d2 >> 26; $h2 = $d2 & 0x3ffffff;
        $d3 += $c; $c = $d3 >> 26; $h3 = $d3 & 0x3ffffff;
        $d4 += $c; $c = $d4 >> 26; $h4 = $d4 & 0x3ffffff;
        $h0 += $c * 5; $c = $h0 >> 26; $h0 &= 0x3ffffff;
        $h1 += $c;
    }

    # フルキャリー
    my $c = $h1 >> 26; $h1 &= 0x3ffffff;
    $h2 += $c; $c = $h2 >> 26; $h2 &= 0x3ffffff;
    $h3 += $c; $c = $h3 >> 26; $h3 &= 0x3ffffff;
    $h4 += $c; $c = $h4 >> 26; $h4 &= 0x3ffffff;
    $h0 += $c * 5; $c = $h0 >> 26; $h0 &= 0x3ffffff;
    $h1 += $c;

    # h + 5 を計算し、2^130 を超えたら h >= p なのでそちらを採用
    my $g0 = $h0 + 5; $c = $g0 >> 26; $g0 &= 0x3ffffff;
    my $g1 = $h1 + $c; $c = $g1 >> 26; $g1 &= 0x3ffffff;
    my $g2 = $h2 + $c; $c = $g2 >> 26; $g2 &= 0x3ffffff;
    my $g3 = $h3 + $c; $c = $g3 >> 26; $g3 &= 0x3ffffff;
    my $g4 = $h4 + $c; $c = $g4 >> 26; $g4 &= 0x3ffffff;

    if ($c) {
        ($h0, $h1, $h2, $h3, $h4) = ($g0, $g1, $g2, $g3, $g4);
    }

    # mod 2^128 で 32bit ワード 4 本へ
    my $w0 = (($h0)       | ($h1 << 26)) & 0xffffffff;
    my $w1 = (($h1 >>  6) | ($h2 << 20)) & 0xffffffff;
    my $w2 = (($h2 >> 12) | ($h3 << 14)) & 0xffffffff;
    my $w3 = (($h3 >> 18) | ($h4 <<  8)) & 0xffffffff;

    # mac = (h + pad) mod 2^128
    my $sum = $w0 + $pad[0]; $w0 = $sum & 0xffffffff; $c = $sum >> 32;
    $sum = $w1 + $pad[1] + $c; $w1 = $sum & 0xffffffff; $c = $sum >> 32;
    $sum = $w2 + $pad[2] + $c; $w2 = $sum & 0xffffffff; $c = $sum >> 32;
    $sum = $w3 + $pad[3] + $c; $w3 = $sum & 0xffffffff;

    return pack 'V4', $w0, $w1, $w2, $w3;
}

# 16 バイト境界までのゼロ詰め（引数はバイト数。AesGcm 側の同名関数と揃える）
sub _pad16 {
    my $mod = $_[0] % 16;
    return $mod ? ("\x00" x (16 - $mod)) : '';
}

# ---------------------------------------------------------------- AEAD

# ChaCha20-Poly1305（IETF, 12 バイト nonce）。
sub aead_chacha20poly1305_ietf_encrypt {
    my ($plaintext, $aad, $nonce12, $key) = @_;
    return _aead_ietf($plaintext, $aad, $nonce12, $key, 1);
}

sub aead_chacha20poly1305_ietf_decrypt {
    my ($data, $aad, $nonce12, $key) = @_;
    return _aead_ietf_decrypt($data, $aad, $nonce12, $key);
}

# XChaCha20-Poly1305（draft-irtf-cfrg-xchacha §2.3）。
#   subkey = HChaCha20(key, nonce[0..15])
#   AEAD   = ChaCha20-Poly1305-IETF(subkey, nonce = 0x00000000 || nonce[16..23])
sub aead_xchacha20poly1305_ietf_encrypt {
    my ($plaintext, $aad, $nonce24, $key) = @_;

    die "nonce must be 24 bytes\n" unless defined $nonce24 && length $nonce24 == 24;

    my $subkey  = hchacha20($key, substr($nonce24, 0, 16));
    my $nonce12 = "\x00\x00\x00\x00" . substr($nonce24, 16, 8);
    return _aead_ietf($plaintext, $aad, $nonce12, $subkey, 1);
}

sub aead_xchacha20poly1305_ietf_decrypt {
    my ($data, $aad, $nonce24, $key) = @_;

    die "nonce must be 24 bytes\n" unless defined $nonce24 && length $nonce24 == 24;

    my $subkey  = hchacha20($key, substr($nonce24, 0, 16));
    my $nonce12 = "\x00\x00\x00\x00" . substr($nonce24, 16, 8);
    return _aead_ietf_decrypt($data, $aad, $nonce12, $subkey);
}

# AEAD の MAC 入力: aad || pad || ct || pad || len(aad) || len(ct)
sub _mac_data {
    my ($aad, $ct) = @_;
    my $clen = length $ct;
    my $tail = NATIVE_U64 ? pack('Q<Q<', length($aad), $clen)
                     : pack('V4', length($aad), 0, $clen, 0);
    # メディアのパケットは aad なし。空文字を連結しない分だけコピーが減る
    return $ct . _pad16($clen) . $tail if $aad eq '';
    return $aad . _pad16(length $aad) . $ct . _pad16($clen) . $tail;
}

sub _aead_ietf {
    my ($plaintext, $aad, $nonce12, $key, $with_tag) = @_;

    $aad = '' unless defined $aad;

    # Poly1305 のワンタイムキー（カウンタ 0 の最初の 32 バイト）
    my $otk = substr(chacha20_block($key, 0, $nonce12), 0, 32);
    # 暗号化はカウンタ 1 から
    my $ct = chacha20_xor($key, 1, $nonce12, $plaintext);

    my $tag = poly1305($otk, _mac_data($aad, $ct));
    return $with_tag ? $ct . $tag : $ct;
}

sub _aead_ietf_decrypt {
    my ($data, $aad, $nonce12, $key) = @_;

    $aad = '' unless defined $aad;
    die "ciphertext too short\n" unless defined $data && length($data) >= 16;

    my $ct  = substr($data, 0, length($data) - 16);
    my $tag = substr($data, -16);

    my $otk = substr(chacha20_block($key, 0, $nonce12), 0, 32);

    die "Poly1305 authentication failed\n"
        unless poly1305($otk, _mac_data($aad, $ct)) eq $tag;

    return chacha20_xor($key, 1, $nonce12, $ct);
}

1;

__END__

=head1 NAME

Disperl::Voice::Crypto - 依存モジュールなしの ChaCha20 / XChaCha20-Poly1305

=head1 SYNOPSIS

    use Disperl::Voice::Crypto;

    my $ct = aead_xchacha20poly1305_ietf_encrypt($pt, $aad, $nonce24, $key);
    my $pt = aead_xchacha20poly1305_ietf_decrypt($ct, $aad, $nonce24, $key);

=head1 DESCRIPTION

Discord の音声接続（transport encryption）で必須の
C<aead_xchacha20_poly1305_rtpsize> を pure Perl で提供する。
RFC 8439 と draft-irtf-cfrg-xchacha のテストベクタで検証済み（t/crypto.t）。

=cut
