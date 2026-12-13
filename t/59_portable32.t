use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use Test::More;
# Exercise the portable paths in normal CI too. Set to 0 to check the native ones.
BEGIN { $ENV{DISPERL_FORCE_32BIT} //= 1 }
use Disperl::UInt64 qw(u64_be u64_le read_u64_be read_u64_le u64_cmp u64_inc add_u32);
use Disperl::Voice::Crypto qw(poly1305 chacha20_block chacha20_xor);
use Disperl::Voice::Ogg;
use Disperl::Voice::Dave;
use Disperl::Voice::Dave::TLS qw(tls_u64);
use Disperl::Voice::Dave::Util qw(encode_uint64 decode_uint64);
use Disperl::Voice::Dave::MLS qw(user_id_identity identity_user_id);
use Disperl::Voice::Dave::KeySchedule qw(media_key_base_secret);
use Disperl::Voice::Dave::AesGcm qw(aes128_encrypt_block);

for my $pair (
    ['0',                   '0000000000000000'],
    ['4294967295',          '00000000ffffffff'],
    ['4294967296',          '0000000100000000'],
    ['9007199254740993',    '0020000000000001'],
    ['1234567890123456789', '112210f47de98115'],
    ['9223372036854775808', '8000000000000000'],
    ['18446744073709551615','ffffffffffffffff'],
) {
    my ($n, $hex) = @$pair;
    my $be = pack('H*', $hex);
    my $le = reverse $be;
    is u64_be($n), $be, "BE $n";
    is u64_le($n), $le, "LE $n";
    is read_u64_be($be), $n, "BE decode $n";
    is read_u64_le($le), $n, "LE decode $n";
    is encode_uint64($n), $be, "DAVE encode $n";
    is decode_uint64($be), $n, "DAVE decode $n";
    is tls_u64($n), $be, "TLS encode $n";
    is(Disperl::Voice::Dave::TLS->new($be)->reader_u64, $n, "TLS decode $n");
    is user_id_identity($n), $be, "MLS identity $n";
    is identity_user_id($be), $n, "MLS member ID $n";
    my $ogg = Disperl::Voice::Ogg->new;
    $ogg->{buf} = "OggS\0\0" . $le . ("\0" x 13);
    is $ogg->_page->{granule}, $n, "Ogg granule $n";
}
is u64_inc('4294967295'), '4294967296', 'carry into high word';
is u64_inc('9007199254740992'), '9007199254740993', 'epoch above exact double range';
is u64_cmp('9007199254740992', '9007199254740993'), -1, 'adjacent epochs stay distinct';
eval { u64_inc('18446744073709551615') };
like $@, qr/overflow/, 'no silent epoch wrap';
eval { u64_be('18446744073709551616') };
like $@, qr/overflow/, 'reject overlong ID';
is add_u32(0xffffffff, 1), 0, '32-bit counter wraps';
is add_u32(0xfffffff0, 960), 944, 'RTP timestamp wraps';
my $id = '1234567890123456789';
my $dave = Disperl::Voice::Dave->new(user_id => $id, group_id => $id, signing_key => '1');
is unpack('H*', $dave->group_id), '112210f47de98115', 'channel ID is BE';
is unpack('H*', media_key_base_secret("\x11" x 32, $id)), '0b46e91b0e30f63cc378b1cf4b6d125f',
    'media key uses full LE user ID';

for my $pair ([0,'ffffffffffffffffffffffffffffffff'], [15,'fbff27e6030028e6030028e6030028ee'],
              [16,'fbffff17faffff17faffff17faffff17'], [17,'7cfe7ff768f81f2763f8bf565df85f86'],
              [4096,'2827279b4c1d3e6b93286238199e131a']) {
    is unpack('H*', poly1305("\xff" x 32, "\xff" x $pair->[0])), $pair->[1], "Poly1305 carry $pair->[0]";
}
my ($key, $nonce) = ("\xff" x 32, "\x80" x 12);
is chacha20_xor($key, 0xffffffff, $nonce, "\0" x 128),
    chacha20_block($key, 0xffffffff, $nonce) . chacha20_block($key, 0, $nonce), 'ChaCha counter wrap';
my $rk = Disperl::Voice::Dave::AesGcm::_expand_key(substr($key, 0, 16));
my $expected = join '', map { aes128_encrypt_block($rk, $nonce . pack('N', $_)) } (0xfffffffe, 0xffffffff, 0, 1, 2);
for my $len (32, 73) {
    is Disperl::Voice::Dave::AesGcm::_ctr_xor($rk, $nonce . pack('N', 0xfffffffd), "\0" x $len),
        substr($expected, 0, $len), "AES counter high bits and wrap ($len bytes)";
}
done_testing;
