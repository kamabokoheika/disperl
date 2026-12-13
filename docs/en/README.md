# disperl documentation

> **Note**: This project, including this documentation, is created by AI
> (see the note at the top of the [main README](../../README.en.md)).

Reference for **disperl**, a Discord Bot library written in Perl.
It covers both the REST API (`Disperl::Client`) and Gateway / WebSocket (`Disperl::Gateway`).

## Module overview

| Module | Role | Main dependencies |
|---|---|---|
| `Disperl::Client` | REST API. Messages, attachments, polls, threads, channels, roles, members, scheduled events, webhooks, interaction responses | core only (`HTTP::Tiny` / `JSON::PP` / `Encode`) |
| `Disperl::Gateway` | Gateway connection. Event reception, presence, reconnection | `IO::Socket::SSL` |
| `Disperl::Voice` | Voice connections. Voice gateway handshake, RTP send/receive, E2EE (DAVE), Ogg / Player | `IO::Socket::SSL` (voice crypto and DAVE are dependency-free pure Perl) |
| `Disperl::Components` | Builders for buttons / select menus / Components V2 / modals | `JSON::PP` |
| `Disperl::Permissions` | Permission name ↔ bitmask conversion, effective permission calculation | core only |
| `Disperl::AuditLog` | Audit log event types (name ↔ numeric conversion) | core only |
| `Disperl::AutoMod` | AutoMod trigger / action / preset types | core only |
| `Disperl::Forum` | Forum / media channel layout, sort order, and tag validation | core only |
| `Disperl::Fun` | Small helpers such as omikuji, 8ball, and affinity checks | core only |
| `Disperl::Sticker` | Sticker types and image formats | core only |
| `Disperl::Stage` | Stage instance privacy levels | core only |
| `Disperl::Commands` | Command / option builders, validation, diff computation, command permission target types | core only |
| `Disperl::Router` | Interaction router (commands / components / modals / autocomplete) | core only |
| `Disperl::HttpInteractions` | Receiving Interactions Endpoint URL requests (Ed25519 signature verification, PING responses, built-in server) | `Crypt::PK::Ed25519` (CryptX). Verification is replaceable |
| `Disperl::EventWebhooks` | Receiving Webhook Events (install / Entitlement notifications, etc. Signature verification, PING responses) | inherits `Disperl::HttpInteractions`; same dependencies |
| `Disperl::OAuth2` | Authorization code flow (PKCE), token exchange / refresh / revoke | core only |
| `Disperl::Guild` | Guild settings and onboarding types | core only |
| `Disperl::Entitlement` | Entitlement / SKU types | core only |
| `Disperl::RoleConnection` | Role connection metadata types | core only |
| `Disperl::Integration` | Guild integration types | core only |
| `Disperl::UInt64` | 64-bit integer utilities (Snowflake, MLS epoch, etc. 32-bit Perl support) | core only |
| `Disperl::WebSocket` | RFC 6455 client (used internally by the Gateway) | `IO::Socket::SSL` (randomness: `/dev/urandom` → `Crypt::PRNG` → SHA fallback) |
| `Disperl::Config` | `.env` loader | core only |

## Page list

| Page | Contents |
|---|---|
| [Tutorial](tutorial.md) | Your first bot (send → buttons → Gateway → commands) |
| [Cookbook](cookbook.md) | Find methods by what you want to do |
| [Client](client.md) | Constructor, return values, errors, rate limits, basic operations |
| [Pagination](pagination.md) | Walk history / members / bans / audit logs automatically with `each_*` |
| [Messages](messages.md) | Body, embeds, components, attachments, polls |
| [Threads](threads.md) | Create, list, join, members, archive |
| [Forums / media](forums.md) | Posts, tags, embedded bodies / components / attachments, layout settings |
| [Channel management](channels.md) | Create, edit, reorder, permission overwrites, delete |
| [Emojis / stickers / soundboard](emojis-stickers.md) | Guild emoji, sticker, and sound management |
| [Stage instances](stage.md) | Start, get, modify, end |
| [Voice](voice.md) | Voice connections, RTP sending, E2EE (DAVE), Ogg / Player sources |
| [App info / command permissions / widget](applications.md) | App info, permission overwrites, widget, preview, vanity URL |
| [Guild settings](guild-settings.md) | Settings, welcome screen, onboarding |
| [Guild admin (screening, integrations, memberships)](guild-admin.md) | Member screening, integrations, voice regions, bulk bans, user guilds |
| [Entitlements / SKU](entitlements.md) | Monetization, entitlements, SKUs, subscriptions |
| [Role connections](role-connections.md) | Linked Roles metadata |
| [OAuth2 / user integrations](oauth2.md) | Authorization code + PKCE, token exchange / refresh / revoke, connected accounts, role connections |
| [Roles](roles.md) | Get, create, edit, reorder, delete, colors and icons |
| [Members](members.md) | List, search, modify, role grants, kick / ban, prune, effective permissions |
| [Audit log](audit-log.md) | Fetch, filter, paging, event types, changes |
| [AutoMod](automod.md) | Rule create / get / modify / delete, triggers, actions |
| [Scheduled events](events.md) | Create, modify, delete, attendees, recurrence |
| [Guilds / users / invites](guilds.md) | Guild info, members, DMs, invites |
| [Webhooks](webhooks.md) | Execution and management, editing sent messages |
| [Interactions](interactions.md) | Responses (types 4–9), followups, command registration |
| [Command builders](commands.md) | `command` / `option` builders, validation, diff sync |
| [Interaction router](router.md) | Dispatching commands, buttons, modals, autocomplete |
| [HTTP interactions](http-interactions.md) | Receiving Interactions Endpoint URL requests (Ed25519 signatures, PING responses) |
| [Webhook Events](event-webhooks.md) | Receiving events over HTTP (installs, Entitlements, Social SDK) |
| [Fun](fun.md) | Omikuji, 8ball, affinity (`Disperl::Fun`) |
| [Gateway](gateway.md) | Connection, events, intents, presence, reconnection |
| [Components](components.md) | Assembling buttons, selects, modals |
| [Configuration](config.md) | `.env` loading rules |
| [CLI](cli.md) | Every `test.pl` command |
| [Limits](limits.md) | The ceilings validated before sending |
| [Troubleshooting](troubleshooting.md) | Common failures and fixes |
| [Glossary](glossary.md) | Discord API terms |

## Minimal example

```perl
use FindBin;
use lib "$FindBin::Bin/lib";
use Disperl::Config qw(load_dotenv);
use Disperl::Client;

load_dotenv("$FindBin::Bin/.env");    # never overwrites existing environment variables

my $client  = Disperl::Client->new(token => $ENV{DISCORD_TOKEN});
my $channel = $ENV{DISCORD_CHANNEL_ID};

my $message = $client->send_message($channel, 'Hello!');
if ($message) {
    print "sent: $message->{id}\n";
} else {
    my $err = $client->last_error;    # { status, code, message }
    warn "$err->{status} $err->{message}\n";
}
```

## Prerequisites

- Perl 5.20 or later (tested on Strawberry Perl 5.42.3)
- Discord API **v10**
- Pass the bot token without the `Bot ` prefix (`Disperl::Client` adds it internally)

## Implementation coverage

### Supported

- Messages: send, edit, delete, fetch, history, replies, embeds, TTS
- Reactions, typing indicators, pinning, bulk delete
- File attachments (up to 10 files in one send)
- Native polls (create, end, fetch voters)
- Threads: create, list, join, leave, members, archive, delete
- Forums / media: posts, tags, embedded bodies / components / attachments, layout settings (`Disperl::Forum`)
- Channels: create, edit, reorder, permission overwrites, delete, invite lists
- Emojis / stickers / soundboard: guild emoji, sticker, and sound CRUD (`Disperl::Sticker`)
- Stage instances: start, get, modify, end (`Disperl::Stage`)
- App info, application command permissions, guild widget / preview / vanity URL (`Disperl::Commands`)
- Guild settings changes, welcome screen, onboarding (`Disperl::Guild`)
- Member screening, integrations, guild templates, voice regions, bulk bans, user guild management (`Disperl::Integration`)
- Server-side permission calculation (guild / channel / role), getting and updating voice states
- Invite target users (Community Invites), create / edit / fetch for individual commands
- Pinning (new API), in-guild message search, incident actions, role member counts
- Pagination (`each_message` / `each_guild_member` / `each_guild_ban` / `each_audit_log_entry`)
- Attachment integration in `send_message` / `edit_message` (`files` / `files_data`), automatic attachment metadata, extended MIME table
- Single subscription fetch, soundboard playback, Slack / GitHub compatible webhooks
- OAuth2: authorization code + PKCE (`Disperl::OAuth2`), client credentials, Bearer endpoints (integrations / role connections), group DMs, OAuth2 member add
- Activities: activity instances, `LAUNCH_ACTIVITY` (type 12)
- Entitlements / SKUs / Subscriptions (`Disperl::Entitlement`)
- Role connection metadata (`Disperl::RoleConnection`)
- Channel follows, voice status, bot profile changes, app edits
- Message extras: stickers, nonce, crossposting, per-reaction deletion, fetch / delete of the original response
- Roles: get, create, edit, reorder, delete, colors / icons / Unicode emoji
- Members: list, search, nicknames, role grant / remove, timeouts, kick / ban / prune
- Permissions: name ↔ bitmask conversion, effective permission calculation (`Disperl::Permissions`)
- Audit log: fetch, filtering by actor / type / period, event name conversion (`Disperl::AuditLog`)
- AutoMod: rule CRUD, trigger / action validation (`Disperl::AutoMod`)
- Scheduled events: list, get, create, modify, delete, attendees
- DMs, guild info, invites
- Webhooks: execute, manage, fetch / edit / delete sent messages
- Gateway: Identify / Resume / Heartbeat / reconnection (exponential backoff, zombie detection) / callback error isolation / presence / typed callbacks / member chunking / sharding / capabilities
- Interactions: buttons, selects, modals, autocomplete, followups
- Interaction router: command paths, `custom_id` (exact / prefix / regex), modals, autocomplete, cooldown, error isolation (`Disperl::Router`)
- HTTP interactions: receiving at an Interactions Endpoint URL. Ed25519 signature verification, PING responses, router delegation, inline responses, built-in server (`Disperl::HttpInteractions`)
- Webhook Events: receiving events over HTTP. Ed25519 signature verification, PING responses (204), per-type handlers, built-in server (`Disperl::EventWebhooks`)
- Command definitions: `command` / `option` builders, type / choices / localization / permission validation, diff sync (`sync_commands`. `Disperl::Commands`)
- Components V2: Container / Section / Text Display / Media Gallery / File / Separator / modals V2
- Slash commands: register, list, delete (guild / global), diff sync
- Rate limits: per-bucket, major parameters, 429 / 5xx retries (exponential backoff for 5xx)
- Voice: voice gateway connection, RTP sending, E2EE (DAVE), Ogg / Player sources (`Disperl::Voice`)

### Not supported

- Guild create / delete (user-account operations)
- User apps / embedded apps
- Lobby, Application Identity Profile, Component Embeds (considered as demand warrants)
- Overflow Menu (types 25 / 26; waiting for a stable release)

## Related pages

- For your first bot, see the [Tutorial](tutorial.md)
- To find things by task, see the [Cookbook](cookbook.md)
- Runnable samples live in `examples/` in the repository
- The repository-root `README.md` is the "get it running first" entry point
