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
> - Network-free tests (57 files / 666 tests) are provided, but **with no warranty**.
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
- `Disperl::Client` uses core modules only
- `Disperl::Gateway` uses `IO::Socket::SSL` (bundled with Strawberry Perl)
- `Disperl::Voice` adds **no** dependencies — the ciphers are bundled pure-Perl
  implementations. `ffmpeg` is only needed to play non-Opus sources (mp3, etc.)
- Signature verification (`HttpInteractions` / `EventWebhooks`) uses `Crypt::PK::Ed25519` (CryptX)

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

- [English index](docs/en/README.md) — translated pages (in progress)
- [Japanese index](docs/README.md) — canonical, full set (40 pages)
- Tutorial / cookbook / per-module references live under `docs/`

## Tests

```sh
prove -l t
```

Network-free (fake UA / WebSocket), 57 files / 666 tests, and `t/` never reads `.env`.
No `Makefile.PL` needed — `prove -l t` and `perl test.pl` are all there is.

## License

[MIT](LICENSE)
