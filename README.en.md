# disperl

[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)
![Perl](https://img.shields.io/badge/perl-5.20%2B-blue)
![AI generated](https://img.shields.io/badge/AI%20generated-102%25-purple)

> [!IMPORTANT]
> **This project is 102% AI-generated**
> (all of it — code, tests, documentation, samples, and this README).
> **If you prefer not to use AI-made projects, this repository is not recommended for you.**
>
> - Decisions on direction and verification of behavior are done by the human owner,
>   but the code is written by AI. The documentation under `docs/` is AI-generated too
> - Network-free tests (60 files / 1087 tests) are provided, but **with no warranty**.
>   Please verify in your own environment before production use
> - License: [MIT](LICENSE)
> - Issues / PRs are welcome; AI may also handle the responses

**A Discord bot library written in pure Perl** — REST API, WebSocket Gateway,
Interactions (buttons / modals / slash commands), and **Voice with E2EE (DAVE)**,
with essentially **zero non-core dependencies**.

The Japanese README ([README.md](README.md)) is the canonical one.
This English version is an entry point; the detailed documentation lives in
[`docs/`](docs/README.md) (Japanese, canonical) with English translations
progressing under [`docs/en/`](docs/en/README.md).

## Highlights

- REST client that runs on Perl core modules only (`HTTP::Tiny` / `JSON::PP` / `Encode`)
- Built-in rate limiting, retries, and multipart attachments
- Gateway event receiving (Identify / Resume / Heartbeat / auto-reconnect)
- Buttons, select menus, modals, Components V2, autocomplete, slash commands
- **Voice connections**: voice gateway v8, RTP sending of 48 kHz / 20 ms Opus,
  playback control — and **E2EE (DAVE)** with MLS 1.0 (RFC 9420), P-256, HPKE and
  AES-128-GCM all implemented in pure Perl with no extra modules
  (since 2026-03, Discord enforces E2EE on regular voice channels, so this is effectively required)
- Audio sources: Ogg Opus (48 kHz / 20 ms) plays **without ffmpeg** via the
  passthrough backend; other formats are re-encoded with ffmpeg
- Interaction router, command builders with diff-sync, OAuth2 (PKCE),
  HTTP interactions endpoint (Ed25519), Webhook Events, timers, presence rotator,
  and small fun utilities (omikuji / 8ball / affinity)

## Requirements

- Perl 5.20+ (tested with Strawberry Perl 5.42.3, 64-bit portable)
  - Perl's integer width selects the native 64-bit path or the 32-bit fallback automatically. Test the fallback on a 64-bit build with `DISPERL_FORCE_32BIT=1 prove -Ilib t`.
  - Pass snowflake IDs and large permission masks as **decimal strings**, e.g. `'1234567890123456789'`, to avoid rounding. On 32-bit Perl, use `permission_names` rather than native `&` to check high bits.
- Dependencies are minimal — **the basics run on core modules alone**

| Feature | Extra requirement | Behavior when absent |
|---|---|---|
| REST (`Disperl::Client`) | none (core only: `HTTP::Tiny` / `JSON::PP` / `Encode` / `Time::HiRes`) | — |
| Gateway (`Disperl::Gateway`) | `IO::Socket::SSL` (bundled with Strawberry Perl) | cannot connect |
| Voice (`Disperl::Voice`) | none (XChaCha20 / MLS 1.0 / P-256 / AES-GCM are bundled pure-Perl) | — |
| Audio sources | Ogg Opus (48 kHz / 20 ms) needs nothing; mp3 etc. need the external `ffmpeg` tool | only passthrough works |
| HTTP interactions / Webhook Events | `Crypt::PK::Ed25519` (CryptX). The built-in HTTP server part is core | signature verification returns 500 (replaceable via `verifier`) |
| OAuth2 (PKCE) | none (`Digest::SHA` is core) | — |
| Tests | `Test::More` (core) | Ed25519 tests skip without CryptX |

Randomness is gathered in order: `/dev/urandom` (UNIX) → `Crypt::PRNG`
(bundled with CryptX) → SHA-based fallback. It works everywhere, but for
**production E2EE voice key generation, CryptX is recommended** (the fallback
random is weak key material).

Notes:

- `ffmpeg` is an external tool (not a CPAN dependency). Convert sources to
  Ogg Opus beforehand and you can run entirely without ffmpeg
- With a `verifier` replacement, `Crypt::PK::Ed25519` is not needed

## Quick start

```sh
git clone https://github.com/kamabokoheika/disperl.git
cd disperl
cp .env.example .env    # put your bot token in DISCORD_TOKEN
perl test.pl check      # verifies token / gateway / channel / guild / permissions
```

```perl
use FindBin;
use lib "$FindBin::Bin/lib";
use Disperl::Config qw(load_dotenv);
use Disperl::Client;

load_dotenv("$FindBin::Bin/.env");

my $client = Disperl::Client->new(token => $ENV{DISCORD_TOKEN});
my $msg = $client->send_message($ENV{DISCORD_CHANNEL_ID}, 'Hello from Perl!');
$client->edit_message($ENV{DISCORD_CHANNEL_ID}, $msg->{id}, 'Edited!');
$client->delete_message($ENV{DISCORD_CHANNEL_ID}, $msg->{id});
```

A voice snippet (joining a voice channel and playing audio):

```perl
use Disperl::Voice;
use Disperl::Voice::Dave;
use Disperl::Voice::Player;

# Gateway op 4 joins the VC; then VOICE_STATE_UPDATE / VOICE_SERVER_UPDATE arrive.
# Since 2026-03 E2EE is enforced, so `dave` is effectively required.
my $dave = Disperl::Voice::Dave->new(user_id => $bot_user_id);
my $voice = Disperl::Voice->new(
    token      => $server_update->{token},
    endpoint   => $server_update->{endpoint},
    server_id  => $guild_id,
    user_id    => $bot_user_id,
    session_id => $voice_state->{session_id},
    dave       => $dave,
);
$voice->connect;

my $player = Disperl::Voice::Player->new(url => 'song.opus.ogg');    # no ffmpeg needed
$player->start;
$voice->play($player);
```

## Documentation

- [English index](docs/en/README.md) — all 38 pages translated
- [Japanese index](docs/README.md) — canonical, full set
- Tutorial / cookbook / per-module references live under `docs/`

## Tests

```sh
prove -l t
```

Network-free (fake UA / WebSocket), 60 files / 1087 tests, and `t/` never reads `.env`.
No `Makefile.PL` needed — `prove -l t` and `perl test.pl` are all there is.

## License

[MIT](LICENSE)
