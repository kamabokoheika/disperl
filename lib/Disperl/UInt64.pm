package Disperl::UInt64;
use strict;
use warnings;
use Config;
use Exporter 'import';

our $VERSION = '0.2.0';
our @EXPORT_OK = qw(NATIVE_U64 u64_be u64_le read_u64_be read_u64_le u64_inc u64_cmp add_u32);

# Discord の ID は 10 進文字列のまま受け取る。狭い Perl では NV を経由せず、
# 16bit 4 語と 10 進 4 桁ずつで変換する。中間値は 65536*10000 未満。
use constant NATIVE_U64 => ($Config{ivsize} >= 8 && !$ENV{DISPERL_FORCE_32BIT}) ? 1 : 0;
my $max = '18446744073709551615';

sub u64_be {
    my ($s) = @_;
    die "expected unsigned 64-bit integer\n" unless defined $s && $s =~ /\A[0-9]+\z/;
    $s =~ s/\A0+(?=[0-9])//;
    die "uint64 overflow\n" if length($s) > 20 || (length($s) == 20 && $s gt $max);
    return pack('Q>', $s) if NATIVE_U64;
    my @w = (0, 0, 0, 0);
    while (length $s) {
        my $c = substr($s, 0, length($s) % 4 || 4, '');
        for my $i (reverse 0 .. 3) {
            $c += 10000 * $w[$i];
            $w[$i] = $c & 65535;
            $c >>= 16;
        }
    }
    return pack('n4', @w);
}

sub read_u64_be {
    my ($bytes) = @_;
    die "expected 8 bytes for uint64\n" unless length($bytes) == 8;
    return unpack('Q>', $bytes) if NATIVE_U64;
    my @w = unpack('n4', $bytes);
    return unpack('x4N', $bytes) unless $w[0] || $w[1];
    my $s = '';
    while (@w) {
        my $c = 0;
        for my $v (@w) {
            $c = $c * 65536 + $v;
            $v = int($c / 10000);
            $c %= 10000;
        }
        shift @w while @w && !$w[0];
        $s = (@w ? sprintf('%04d', $c) : $c) . $s;
    }
    return $s;
}

sub u64_le      { return NATIVE_U64 ? pack('Q<', $_[0]) : scalar reverse u64_be($_[0]) }
sub read_u64_le { return NATIVE_U64 ? unpack('Q<', $_[0]) : read_u64_be(scalar reverse $_[0]) }
sub u64_cmp     { return NATIVE_U64 ? $_[0] <=> $_[1] : u64_be($_[0]) cmp u64_be($_[1]) }

# 32bit カウンタの加算。UV の範囲を超えた値をビット演算に渡さない。
sub add_u32 {
    return ($_[0] + $_[1]) & 0xffffffff if NATIVE_U64;
    my $v = $_[0] + $_[1];
    return $v >= 4294967296 ? $v - 4294967296 : $v;
}

sub u64_inc {
    if (NATIVE_U64) {
        die "uint64 overflow\n" if $_[0] >= $max;
        return $_[0] + 1;
    }
    my @w = unpack('n4', u64_be($_[0]));
    for my $i (reverse 0 .. 3) {
        return read_u64_be(pack('n4', @w)) if ++$w[$i] <= 65535;
        $w[$i] = 0;
    }
    die "uint64 overflow\n";
}

1;
