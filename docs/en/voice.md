# Voice connections

This page covers `Disperl::Voice` — joining voice channels, RTP sending, and
E2EE (DAVE).

- `Disperl::Voice` — voice gateway (v8) handshake, RTP sending, playback control
- `Disperl::Voice::Dave` — Discord's E2EE ([DAVE](https://github.com/discord/dave-protocol)).
  Since 2026-03, voice channels enforce E2EE
- `Disperl::Voice::Crypto` — XChaCha20-Poly1305 (transport cipher, RFC 8439)
- `Disperl::Voice::Ogg` — demuxer that extracts Opus packets from ffmpeg's
  libopus output (`-f ogg`)
- `Disperl::Voice::Player` — audio source for yt-dlp + ffmpeg (libopus, 48 kHz, 20 ms)

No additional CPAN dependencies (Perl core + `IO::Socket::SSL` at most).

## Table of contents

- [Connecting to voice](#connecting-to-voice)
- [Playback](#playback)
- [E2EE (DAVE)](#e2ee-dave)
- [Sources (Ogg / Player)](#sources-ogg--player)
- [Module list](#module-list)
- [Related pages](#related-pages)

## Connecting to voice

Collect the five required values from `VOICE_STATE_UPDATE` and
`VOICE_SERVER_UPDATE` (or the `voice_states` in `READY`), then pass them in.

```perl
my $dave  = Disperl::Voice::Dave->new(user_id => $bot_user_id);
$dave->setup_keys;                     # generate keys (persistence is your call)

my $voice = Disperl::Voice->new(
    token      => $voice_server_update->{token},
    endpoint   => $voice_server_update->{endpoint},
    server_id  => $guild_id,
    user_id    => $bot_user_id,
    session_id => $voice_state_update->{session_id},
    dave       => $dave,               # E2EE (without it, transport cipher only)
    on_state     => sub { ... },
    on_track_end => sub { ... },
    on_error     => sub { ... },
);

$voice->connect;                       # handshake (blocking)
```

The event loop side:

```perl
my $timeout = $voice->idle_timeout // 1;
... select on $voice->fh / $voice->udp_fh for $timeout ...
$voice->pump;                          # receive / heartbeat / frame sending
```

- identify sends `max_dave_protocol_version` of 1 when `dave` is passed, 0 otherwise
- `select_protocol` is sent once per session (re-sending it gets you disconnected with 4006)
- On disconnect, re-join the VC from your side (gateway op 4), re-acquire
  `VOICE_SERVER_UPDATE`, and call `connect` again on the same `Disperl::Voice` object

## Playback

Pass an object that provides `next_frame()` (returns one 20 ms Opus frame, or
undef when nothing is available) and `done` (true at end of track).

```perl
$voice->play($source);
$voice->pause;     # sends 5 silence frames, then pauses
$voice->resume;
$voice->stop_source;   # 5 silence frames + on_track_end('stopped')
```

- When a track ends, 5 silence frames are sent and `on_track_end('finished')` fires
- Frames are sent on a 20 ms schedule, catching up by at most 10 frames

## E2EE (DAVE)

DAVE is Discord's E2EE: a group key exchange built on MLS
([RFC 9420](https://www.rfc-editor.org/rfc/rfc9420.html)) plus per-frame
AES-128-GCM media encryption. The voice gateway acts as the MLS external
sender (delivery service).

```perl
my $dave = Disperl::Voice::Dave->new(user_id => $bot_user_id);
$dave->setup_keys;        # signing key / HPKE keys. Pass seed_file to persist and reuse them

# Feed DAVE messages from the voice gateway
$dave->handle_json($msg)     if $msg->{op} == 24;      # prepare_epoch etc.
$dave->handle_binary($bin);                            # binary opcodes 20-31

# Drain the outbound queue onto the WS ($voice->pump does this internally)
for my $json ($dave->drain_outbound_json) { $ws->send_text($json) }
for my $bin  ($dave->drain_outbound)      { $ws->send_frame(0x2, $bin) }

# Media frames
my $frame = $dave->encrypt_frame($opus);
my $opus  = $dave->decrypt_frame($frame, $sender_user_id);
```

- Passing `dave` to `Disperl::Voice` sends `max_dave_protocol_version: 1` in
  identify; when `select_protocol_ack` reports a `dave_protocol_version` of 1 or
  higher, outgoing frames are wrapped with DAVE before the transport cipher
  (silence frames pass through in plaintext)
- Media frame format: `ciphertext || tag(8) || ULEB128(nonce) || ULEB128 ranges || size || 0xFAFA`
- The key ratchet base secret is `MLS-Exporter("Discord Secure Frames v0", LE64(userID), 16)`
- The generation is the top byte of the nonce (ratchets every 2^24 frames;
  the nonce resets on epoch changes)
- Where to store keys (`seed_file`) is the caller's decision (a bot keeps the
  same identity across sessions)

### MLS implementation coverage

Ciphersuite 2 only (P-256 + AES-128-GCM + SHA-256). Basic credentials,
Add / Remove proposals, Welcome, Commit, and ratchet_tree extension decoding
are supported. P-256 ECDH / ECDSA is implemented in pure Perl (no modules).

## Sources (Ogg / Player)

Two building blocks that stream sources in 20 ms frames:

```perl
my $player = Disperl::Voice::Player->new(url => 'https://example.com/song.mp3');
$player->start;
$voice->play($player);     # Player implements next_frame / done
```

Player accepts http(s) direct links and local files, and has two backends
(`backend` to select; the default `auto` judges by extension):

| Backend | For | ffmpeg | Volume |
|---|---|---|---|
| `passthrough` | ogg/opus (48 kHz, 20 ms, 960 samples) | not needed | not adjustable |
| `ffmpeg` | other formats | required | adjustable |

- `passthrough` inspects OpusHead and the frame length; non-20 ms streams
  (60 ms etc.) and non-Ogg streams raise an error. Volume changes
  (`volume != 1.0`) are also not available
- ffmpeg is an external tool (not a CPAN dependency). Resolving URLs
  (search terms, playlists, etc.) is the caller's responsibility
- Without ffmpeg, use passthrough ogg/opus sources, or pass any object that
  implements `next_frame` / `done` directly to `play`

`Disperl::Voice::Ogg` is just an ogg page demuxer (OpusHead / OpusTags are
skipped; lacing values of 255 spanning multiple pages are supported):

```perl
my $demux = Disperl::Voice::Ogg->new;
my @opus_packets = $demux->feed($ogg_bytes);
```

## Module list

| Module | Role |
|---|---|
| `Disperl::Voice` | voice gateway v8 connection, RTP sending, playback control (play / pause / resume / stop) |
| `Disperl::Voice::Dave` | DAVE (E2EE). MLS key exchange + media frame encryption |
| `Disperl::Voice::Dave::MLS` | MLS 1.0 (RFC 9420) serializer and signatures (ciphersuite 2) |
| `Disperl::Voice::Dave::MLSState` | group state. Welcome / Commit handling, exporter derivation |
| `Disperl::Voice::Dave::MLSTree` | array-based ratchet tree indexes and tree_hash |
| `Disperl::Voice::Dave::KeySchedule` | RFC 9420 §8 key schedule + DAVE media key derivation |
| `Disperl::Voice::Dave::P256` | dependency-free P-256 (Montgomery CIOS) ECDH / ECDSA |
| `Disperl::Voice::Dave::AesGcm` | dependency-free AES-128-GCM (8/16-byte tags) |
| `Disperl::Voice::Dave::Hpke` | HPKE (RFC 9180) base mode (DHKEM(P-256) / HKDF-SHA256 / AES-128-GCM) |
| `Disperl::Voice::Dave::Hkdf` | HKDF-SHA256 / ExpandWithLabel / MLS-Exporter |
| `Disperl::Voice::Dave::TLS` | RFC 9420 TLS presentation language (with variable-length `<V>`) |
| `Disperl::Voice::Crypto` | XChaCha20-Poly1305 (transport cipher) |
| `Disperl::Voice::Ogg` | ogg page demuxer (`feed` → Opus packet stream) |
| `Disperl::Voice::Player` | sources (ogg/opus passthrough without ffmpeg / ffmpeg re-encode) |

## Related pages

- [Stage instances](stage.md)
- [Gateway](gateway.md)
- [Tutorial](tutorial.md)
