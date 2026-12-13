# Disperl::Gateway

Connects to the Discord Gateway (WebSocket) and receives events. Beyond
Identify / Resume / Heartbeat / automatic reconnection / presence changes, it
supports typed callbacks, guild member requests, and sharding.

## Table of contents

- [Basic receiving](#basic-receiving)
- [Constructor](#constructor)
- [Callbacks](#callbacks)
- [Typed callbacks](#typed-callbacks)
- [Guild member requests](#guild-member-requests)
- [Sharding](#sharding)
- [Capabilities](#capabilities)
- [Intents](#intents)
- [Reconnection](#reconnection)
- [Saving and restoring sessions](#saving-and-restoring-sessions)
- [Presence](#presence)
- [Timers](#timers)
- [Related pages](#related-pages)

## Basic receiving

```perl
use Disperl::Client;
use Disperl::Gateway;

my $client = Disperl::Client->new(token => $ENV{DISCORD_TOKEN});

my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => [qw(GUILDS GUILD_MESSAGES MESSAGE_CONTENT)],
    on_message => sub {
        my $msg = shift;
        return if $msg->{author}{bot};          # ignore the bot itself
        $client->send_message($msg->{channel_id}, "echo: $msg->{content}");
    },
);

$gw->run;    # blocks until stop() is called
```

## Constructor

| Argument | Default | Description |
|---|---|---|
| `token` | (required) | Bot token, raw (no `Bot ` prefix) |
| `intents` | `GUILDS \| GUILD_MESSAGES` (513) | Integer, or array of names |
| `on_event` | — | `sub { my ($type, $data, $raw) = @_ }` for every event |
| `on_message` | — | Only for `MESSAGE_CREATE` |
| `on_interaction` | — | Only for `INTERACTION_CREATE` (all types) |
| `on_command` | — | type 2 (slash commands) only |
| `on_component` | — | type 3 (buttons / selects) only |
| `on_autocomplete` | — | type 4 (autocomplete) only |
| `on_modal` | — | type 5 (modal submits) only |
| `router` | — | A `Disperl::Router`; wires all interaction callbacks at once ([Router](router.md)) |
| `on_ready` | — | Only for `READY` |
| `on_error` | `warn` if unset | Connection errors / reconnection notices |
| `shard` | — | `[id, count]` ([Sharding](#sharding)) |
| `capabilities` | — | Integer, or array of names ([Capabilities](#capabilities)) |
| typed | — | `on_guild_create` / `on_message_update` etc. ([Typed callbacks](#typed-callbacks)) |
| `reconnect` | `1` | Whether to auto-reconnect |
| `resume_session` | — | Previous `{ session_id, seq }`. Starts with Resume on the first connect ([Saving and restoring sessions](#saving-and-restoring-sessions)) |
| `on_session` | — | `sub { my ($session) = @_ }`. Called on READY / RESUMED and every event that advances `seq` |
| `max_reconnects` | `5` | Cap for consecutive errors (reset by READY) |
| `reconnect_delay` | `5` | Seconds before reconnecting on 4008 (rate limit) |
| `error_backoff` | `1` | Base seconds for the error-reconnect exponential backoff |
| `max_backoff` | `30` | Upper bound of the error-reconnect wait (seconds) |
| `timeout` | `60` | Receive timeout in seconds |
| `max_message_size` | 32 MiB | Max received message size in bytes. `0` = unlimited |
| `url` | `wss://gateway.discord.gg/?v=10&encoding=json` | Endpoint |
| `ws_class` | `Disperl::WebSocket` | Replaceable (for tests) |
| `sleep` | `sub { sleep $_[0] }` | Wait hook for reconnections (for tests) |
| `status` | Discord's default | `online` / `idle` / `dnd` / `invisible` / `offline` |
| `activity` | — | A string, or `{ type => ..., name => ... }` |
| `activities` | — | Array of activities (for multiple) |
| `afk` | `0` | Whether the bot counts as AFK |
| `since` | `null` | When it went idle (Unix ms). `0` for null |
| `presence_interval` | `4` | Minimum interval between presence updates (seconds) |

Reference accessors:

| Method | Content |
|---|---|
| `$gw->intents` | Current intent bitmask |
| `$gw->session_id` | Session ID (after READY) |
| `$gw->seq` | Current sequence number (advances per event) |
| `$gw->application_id` | Application ID (after READY) |
| `$gw->user` | The bot's own user (after READY) |
| `$gw->is_running` | Whether `run` is active |
| `$gw->presence` | Current presence (`undef` if unset) |
| `$gw->shard` | Shard `[id, count]` (`undef` if unset) |
| `$gw->capabilities` | Capabilities bitmask (`undef` if unset) |

`stop()` ends the loop.

Send-side operations:

| Method | Description |
|---|---|
| `$gw->request_guild_members($guild_id, %opts)` | Request members (op 8, [Guild member requests](#guild-member-requests)) |
| `$gw->request_soundboard_sounds(@guild_ids)` | Request soundboard sounds (op 31). Results arrive via `on_soundboard_sounds` |
| `$gw->request_channel_info($guild_id, @fields)` | Request transient channel info (op 43). `fields` are `status` / `voice_start_time` |
| `$gw->set_presence(%args)` | Change presence |

## Callbacks

`on_event` is called for **every** Dispatch event. It can be combined with
individual callbacks.

```perl
my $gw = Disperl::Gateway->new(
    token    => $ENV{DISCORD_TOKEN},
    on_event => sub {
        my ($type, $data, $raw) = @_;
        print "event: $type\n";
    },
    on_message => sub { ... },
);
```

On `INTERACTION_CREATE`, `on_interaction` runs first, then
`on_command` / `on_component` / `on_autocomplete` / `on_modal` run per type
(note that several callbacks run for the same event).

Passing `router` wires those four callbacks to the router. Explicit `on_*`
arguments take precedence.

## Typed callbacks

Per-event callbacks can be passed to the constructor. Arguments are
`($data, $raw)` (`$raw` is the raw message including `op` / `t` / `s`).

```perl
my $gw = Disperl::Gateway->new(
    token          => $ENV{DISCORD_TOKEN},
    intents        => [qw(GUILDS GUILD_MEMBERS GUILD_MESSAGES)],
    on_message     => sub { ... },
    on_message_update => sub {
        my ($data, $raw) = @_;
        print "edited: $data->{id}\n";
    },
    on_guild_member_add => sub {
        my ($data) = @_;
        print "joined: $data->{user}{username}\n";
    },
);
```

| Callback | Event |
|---|---|
| `on_message` / `on_message_update` / `on_message_delete` / `on_message_delete_bulk` | `MESSAGE_*` |
| `on_reaction_add` / `on_reaction_remove` / `on_reaction_remove_all` / `on_reaction_remove_emoji` | `MESSAGE_REACTION_*` |
| `on_poll_vote_add` / `on_poll_vote_remove` | `MESSAGE_POLL_VOTE_*` |
| `on_typing_start` | `TYPING_START` |
| `on_guild_create` / `on_guild_update` / `on_guild_delete` | `GUILD_*` |
| `on_guild_member_add` / `on_guild_member_update` / `on_guild_member_remove` | `GUILD_MEMBER_*` |
| `on_guild_members_chunk` | `GUILD_MEMBERS_CHUNK` |
| `on_guild_ban_add` / `on_guild_ban_remove` | `GUILD_BAN_*` |
| `on_guild_role_create` / `on_guild_role_update` / `on_guild_role_delete` | `GUILD_ROLE_*` |
| `on_guild_emojis_update` / `on_guild_stickers_update` | `GUILD_EMOJIS_UPDATE` / `GUILD_STICKERS_UPDATE` |
| `on_guild_integrations_update` / `on_integration_create` / `on_integration_update` / `on_integration_delete` | `GUILD_INTEGRATIONS_UPDATE` / `INTEGRATION_*` |
| `on_channel_create` / `on_channel_update` / `on_channel_delete` | `CHANNEL_*` |
| `on_channel_info` / `on_channel_pins_update` | `CHANNEL_INFO` / `CHANNEL_PINS_UPDATE` |
| `on_thread_create` / `on_thread_update` / `on_thread_delete` | `THREAD_*` |
| `on_thread_list_sync` / `on_thread_member_update` / `on_thread_members_update` | `THREAD_LIST_SYNC` / `THREAD_MEMBER*_UPDATE` |
| `on_invite_create` / `on_invite_delete` | `INVITE_*` |
| `on_presence_update` | `PRESENCE_UPDATE` |
| `on_voice_state_update` | `VOICE_STATE_UPDATE` |
| `on_voice_channel_status_update` / `on_voice_channel_start_time_update` / `on_voice_channel_effect_send` | `VOICE_CHANNEL_*` |
| `on_soundboard_sound_create` / `on_soundboard_sound_update` / `on_soundboard_sound_delete` / `on_soundboard_sounds_update` | `GUILD_SOUNDBOARD_SOUND_*` |
| `on_soundboard_sounds` | `SOUNDBOARD_SOUNDS` |
| `on_scheduled_event_create` / `on_scheduled_event_update` / `on_scheduled_event_delete` | `GUILD_SCHEDULED_EVENT_*` |
| `on_scheduled_event_user_add` / `on_scheduled_event_user_remove` | `GUILD_SCHEDULED_EVENT_USER_*` |
| `on_automod_action` | `AUTO_MODERATION_ACTION_EXECUTION` |
| `on_automod_rule_create` / `on_automod_rule_update` / `on_automod_rule_delete` | `AUTO_MODERATION_RULE_*` |
| `on_entitlement_create` / `on_entitlement_update` / `on_entitlement_delete` | `ENTITLEMENT_*` |
| `on_subscription_create` / `on_subscription_update` / `on_subscription_delete` | `SUBSCRIPTION_*` |
| `on_command_permissions_update` | `APPLICATION_COMMAND_PERMISSIONS_UPDATE` |
| `on_audit_log_entry_create` | `GUILD_AUDIT_LOG_ENTRY_CREATE` |

- Events without a typed callback are ignored (`on_event` still runs for all)
- `READY` / `RESUMED` / `INTERACTION_CREATE` run their dedicated callbacks (`on_ready` etc.)
- Typed callbacks run **before** `on_event`

## Guild member requests

With `GUILD_MEMBERS` (Privileged Intent) enabled you can request the member
list. Results arrive as `GUILD_MEMBERS_CHUNK` in `on_guild_members_chunk`.

```perl
# the callback uses $gw, so declare it first
my $gw;
$gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => [qw(GUILDS GUILD_MEMBERS)],
    on_guild_members_chunk => sub {
        my ($data) = @_;
        print "$data->{guild_id}: ",
            scalar(@{ $data->{members} || [] }), " members\n";
    },
    on_ready => sub {
        $gw->request_guild_members($guild_id);                 # all (limit 0)
        $gw->request_guild_members($guild_id, query => 'kama'); # search by name
        $gw->request_guild_members($guild_id, presets => ['online']);
        $gw->request_guild_members($guild_id, user_ids => [$id1, $id2]);
    },
);

$gw->run;
```

| Key | Description |
|---|---|
| (omitted) | Request all members (`limit => 0`) |
| `query` | Filter by username / nickname |
| `limit` | 0–100. `0` means all |
| `presets` | Array of `online` / `offline` |
| `user_ids` | Array of specific users (up to 100) |
| `nonce` | Arbitrary string attached to the chunks |

- Calling it before connecting or before READY `die`s
- Bulk fetching is rate limited; keep it to about once per guild

## Sharding

Large bots split connections into shards. Passing `shard => [id, count]`
includes `shard` in Identify.

```perl
my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    shard   => [ 0, 2 ],          # shard 0 of 2
    intents => [qw(GUILDS GUILD_MESSAGES)],
);

print @{ $gw->shard };            # 0 2
```

- `id` is `0` to `count - 1`; out-of-range values `die`
- The recommended shard count is `$client->get_gateway_bot->{shards}`
- In the CLI: `perl test.pl watch --shard 0/2`

## Capabilities

`capabilities` is a separate bitfield included in Identify that switches
**connection behavior** (`intents` select the received events).

```perl
my $gw = Disperl::Gateway->new(
    token        => $ENV{DISCORD_TOKEN},
    capabilities => ['CHANNEL_OBFUSCATION'],   # or the integer 1 << 15
);

print $gw->capabilities;    # 32768

# build a bitmask from names
my $bits = Disperl::Gateway->capability_bits('CHANNEL_OBFUSCATION');
```

| Name | Value | Description |
|---|---|---|
| `CHANNEL_OBFUSCATION` | `1 << 15` | Receive metadata of channels you lack access to in obfuscated form (an opt-in for testing) |

- If unset, `capabilities` is not included in Identify
- In the CLI: `perl test.pl watch --capabilities CHANNEL_OBFUSCATION`

## Intents

`intents` takes an integer bitmask or an array of names. Use `intent_bits` to
build bits from names.

```perl
my $bits = Disperl::Gateway->intent_bits(qw(GUILDS MESSAGE_CONTENT));

my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => $bits,
);
```

| Name | Bit | Notes |
|---|---|---|
| `GUILDS` | `1 << 0` | |
| `GUILD_MEMBERS` | `1 << 1` | **Privileged** |
| `GUILD_MODERATION` | `1 << 2` | |
| `GUILD_EMOJIS_AND_STICKERS` | `1 << 3` | |
| `GUILD_INTEGRATIONS` | `1 << 4` | |
| `GUILD_WEBHOOKS` | `1 << 5` | |
| `GUILD_INVITES` | `1 << 6` | |
| `GUILD_VOICE_STATES` | `1 << 7` | |
| `GUILD_PRESENCES` | `1 << 8` | **Privileged** |
| `GUILD_MESSAGES` | `1 << 9` | |
| `GUILD_MESSAGE_REACTIONS` | `1 << 10` | |
| `GUILD_MESSAGE_TYPING` | `1 << 11` | |
| `DIRECT_MESSAGES` | `1 << 12` | |
| `DIRECT_MESSAGE_REACTIONS` | `1 << 13` | |
| `DIRECT_MESSAGE_TYPING` | `1 << 14` | |
| `MESSAGE_CONTENT` | `1 << 15` | **Privileged** |
| `GUILD_SCHEDULED_EVENTS` | `1 << 16` | |

- The default is `GUILDS | GUILD_MESSAGES` (513)
- Without `MESSAGE_CONTENT`, `$msg->{content}` is empty
- Privileged Intents must be enabled in the Developer Portal's Bot settings

## Reconnection

On every disconnect, `run` decides as follows and reconnects.

| Situation | Behavior |
|---|---|
| Normal close / resumable | Resume (`op 6`) |
| `4006` / `4007` / `4009` | Discard the session and re-Identify |
| Invalid Session (not resumable) | Wait 1–5 seconds, then retry |
| `4008` (rate limited) | Wait `reconnect_delay` seconds, then reconnect |
| `4004` / `4010`–`4014` | **Do not reconnect** (bad token or intents) |
| Heartbeat ACK missing | Treat as a zombie connection and reconnect |
| `op 7` (Reconnect) | Reconnect |

- The consecutive-failure counter resets to 0 on READY / RESUMED
- Past `max_reconnects` failures, `run` returns (it does not `die`)
- Error reconnections use **exponential backoff**: `error_backoff * 2^(failures-1)`, capped at `max_backoff`
- Generic closes and zombie detection wait **1 second** before resuming (prevents tight reconnect loops)
- WebSocket mask keys come from `/dev/urandom` → CryptX's `Crypt::PRNG` (SHA-based fallback on machines without either)
- `reconnect => 0` disables auto reconnection
- On Resume, the `resume_gateway_url` received in READY is used
- The first Heartbeat is jittered randomly within `heartbeat_interval`

Errors are passed to `on_error` as strings (`warn` if unset).
`on_error => sub {}` silences them. Even if `on_error` dies, the connection is kept.

### Callback error isolation

If a callback like `on_message` dies, the connection does not drop. The error
is passed to `on_error` as `Error in on_message callback: ...` and later events
keep being processed.

```perl
my $gw = Disperl::Gateway->new(
    token      => $ENV{DISCORD_TOKEN},
    on_message => sub { die "boom\n" },
    on_error   => sub { warn "handler error: $_[0]\n" },
);
```

## Saving and restoring sessions

You can Resume the previous session even after restarting the process. Save
`session_id` and `seq` in `on_session`, and pass them as `resume_session` on
the next launch.

```perl
my $state = "$FindBin::Bin/gateway-state.json";

my $saved;
if (-f $state) {
    $saved = decode_json(do { local $/; open my $fh, '<:raw', $state; <$fh> });
}

my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => [qw(GUILDS)],
    # called per event, so keep the save light
    on_session     => sub {
        my ($session) = @_;    # { session_id => ..., seq => ... }
        open my $fh, '>:raw', $state;
        print {$fh} encode_json($session);
        close $fh;
    },
    resume_session => $saved,    # undef is fine if none (normal Identify)
);
```

- `on_session` runs on READY / RESUMED and on every event that advances `seq`
- If a saved session is invalid, it automatically falls back to Identify
  (treated the same as Invalid Session; see [Reconnection](#reconnection))
- Events Discord replayed arrive during Resume
  (retention is limited, so old sessions may fail to restore)
- `resume_session` is only used when no live session exists. Once a Resume
  succeeds, everything is the same as a normal in-process Resume
- Read the current values with `$gw->session_id` / `$gw->seq`

## Presence

```perl
# initial status at connect time
my $gw = Disperl::Gateway->new(
    token    => $ENV{DISCORD_TOKEN},
    status   => 'idle',
    activity => 'standing by',
);

# change while connected
$gw->set_presence(status => 'online');
$gw->set_presence(status => 'dnd', activity => 'working');
$gw->set_presence(status => 'invisible');          # appears offline
$gw->set_presence(activity => { type => 'watching', name => 'the stream' });
$gw->set_presence(activity => []);                 # clear activities
```

`activity` types:

| Name | Numeric |
|---|---|
| `playing` | 0 |
| `streaming` | 1 |
| `listening` | 2 |
| `watching` | 3 |
| `custom` | 4 |
| `competing` | 5 |

```perl
$gw->set_presence(activity => {
    type  => 'custom',
    state => 'working',
    emoji => { name => '💻' },
});
```

Rules:

- `set_presence` carries over unspecified fields from the current values
- Applied at the next Identify before connecting, or right after READY while connected
- `streaming` requires `url`
- `custom` puts the display text in `state` (`name` defaults to `Custom Status`)
- Pass `emoji` as a hash with either `name` or `id`
- Changes last only while the Gateway is connected; on disconnect it returns to plain offline
- Throttled to a 4-second interval by default to respect Discord's cap (5 per 20 seconds)
- While throttled, only the latest change is sent
- `invisible` looks offline to other users (the bot keeps working)
- Cannot be changed via REST (uses Gateway `op 3`)

### Presence rotation

`rotate_presence` switches presence texts on an interval.

```perl
$gw->rotate_presence(
    messages => ['napping', 'try /omikuji', 'on call'],
    interval => 30,        # seconds (min 5, default 30)
    status   => 'idle',    # optional
    type     => 'watching' # playing / streaming / listening / watching / competing
);
$gw->run;
```

- `type` defaults to `watching`; each message becomes a "watching ..." activity
- Stop with `$gw->stop_rotate_presence`
- Can be combined with `set_presence` (rotation overwrites on its next tick)
- Sending follows the internal rate limit (`presence_interval`)

## Timers

`every` / `after` register timers that ride the Gateway run loop. Stats
flushing, periodic announcements, and post-processing can be written **without
forks or hand-rolled management**.

```perl
$gw->every(300 => \&flush_stats, name => 'stats');   # every 5 minutes (named)
$gw->every(30  => sub { ... });                      # unnamed (auto-numbered)
$gw->after(10  => sub { ... });                      # once, 10 seconds later
$gw->cancel_timer('stats');                          # cancel by name
$gw->cancel_all_timers;                              # cancel all
```

- Callbacks **receive `$gw`** (so they can call `$gw->set_presence` etc.)
- They fire **only while connected (after READY)**. Skipped while disconnected or reconnecting
- A dying callback flows to `on_error` and does not stop the loop (repeating timers are not removed)
- Re-registering the same `name` overwrites it — good for idempotent setup in `on_ready`
- The receive wait is capped at 1 second, so the firing granularity is about 1 second

> **Note**: heavy callbacks (several seconds) stall event processing. For heavy
> work like yt-dlp resolution or AI calls, do not do it in the callback —
> **fork and hand it to a child process** (fork is the cheapest on Linux VPSes).

## Related pages

- [Tutorial](tutorial.md)
- [Cookbook](cookbook.md)
- [Interactions](interactions.md)
- [Router](router.md)
- [Members](members.md)
- [Client](client.md)
- [Troubleshooting](troubleshooting.md)
