# Tutorial (your first bot)

A step-by-step path from zero to a running bot with disperl.

1. Send a message (REST only)
2. React to a button (components + response)
3. Stay connected and receive events (Gateway)
4. Register a slash command

## Table of contents

- [1. Preparation](#1-preparation)
- [2. Sending a message](#2-sending-a-message)
- [3. Embeds and attachments](#3-embeds-and-attachments)
- [4. Reacting to a button](#4-reacting-to-a-button)
- [5. Staying connected (Gateway)](#5-staying-connected-gateway)
- [6. Slash commands](#6-slash-commands)
- [7. When things go wrong](#7-when-things-go-wrong)
- [Related pages](#related-pages)

## 1. Preparation

What you need:

- Perl 5.20+
- A bot token (Discord Developer Portal → Applications → Bot)
- `IO::Socket::SSL` if you use the Gateway (WebSocket) — bundled with Strawberry Perl

Create `.env` (already gitignored; template in `.env.example`).

```sh
cp .env.example .env
```

```sh
# .env
DISCORD_TOKEN=your-token        # no "Bot " prefix (added by the code)
DISCORD_CHANNEL_ID=destination-channel-id
```

First, verify connectivity with the CLI.

```sh
perl test.pl check
```

```text
Token OK: mybot (id: 123456789012345678)
Gateway OK: recommended shards 1 / sessions left 999/1000 (resets in 23.9 hours)
Channel OK: #general (id: 234567890123456789, type: text)
Guild OK: Test Server (id: 345678901234567890, owner id: 456789012345678901)
Member OK: mybot (1 role: mybot)
Permissions OK: VIEW_CHANNEL, SEND_MESSAGES, EMBED_LINKS, ATTACH_FILES, READ_MESSAGE_HISTORY
```

If you see a permissions NG or an error, see [7. When things go wrong](#7-when-things-go-wrong).

## 2. Sending a message

The smallest script.

```perl
use FindBin;
use lib "$FindBin::Bin/lib";
use Disperl::Config qw(load_dotenv);
use Disperl::Client;

load_dotenv("$FindBin::Bin/.env");    # does not overwrite existing env vars

my $client  = Disperl::Client->new(token => $ENV{DISCORD_TOKEN});
my $channel = $ENV{DISCORD_CHANNEL_ID};

my $message = $client->send_message($channel, 'Hello, world!');
if ($message) {
    print "sent: $message->{id}\n";
} else {
    my $err = $client->last_error;    # { status, code, message }
    warn "$err->{status} $err->{message}\n";
}
```

- On success a hash (the sent message); on failure `undef` and `last_error`
- Missing arguments or limit violations **`die` before sending** (different from API errors)
- Details in [Client](client.md)

## 3. Embeds and attachments

```perl
# embed (content is optional)
$client->send_message($channel, undef, {
    embeds => [{
        title       => 'Started',
        description => 'version 1.0',
        color       => 0x5865F2,
        fields      => [ { name => 'Server', value => 'production', inline => 1 } ],
    }],
});

# attachments (up to 10; attachments metadata is generated automatically)
$client->send_message($channel, 'here is the log', { files => ['memo.txt'] });
$client->send_file($channel, 'memo.txt', content => 'here is the log');    # or the dedicated method
```

- The content limit is 2,000 characters (over that it `die`s)
- Mentions are not resolved by default (`allowed_mentions` defaults to `{ parse => [] }`).
  To mention, pass `allowed_mentions => { parse => ['users'] }`

Details in [Messages](messages.md) and [Limits](limits.md).

## 4. Reacting to a button

Send a message with buttons.

```perl
use Disperl::Components qw(action_row button);

my $message = $client->send_message($channel, 'Continue?', {
    components => [
        action_row(
            button(style => 'success', label => 'Yes', custom_id => 'run:yes'),
            button(style => 'danger',  label => 'No',  custom_id => 'run:no'),
        ),
    ],
});
```

Handle clicks in the Gateway's `on_component`.

```perl
my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => [qw(GUILDS GUILD_MESSAGES)],
    on_component => sub {
        my ($i) = @_;
        my $choice = $i->{data}{custom_id} eq 'run:yes' ? 'Yes' : 'No';

        # edit the clicked message in place (type 7)
        $client->update_interaction_message(
            $i->{id}, $i->{token}, "You chose \"$choice\"",
        );

        # to show it only to the clicker, use ephemeral
        # $client->reply_interaction($i->{id}, $i->{token}, 'done', ephemeral => 1);
    },
);
```

- Received data is `$i->{id}` / `$i->{token}` / `$i->{data}` ([Interactions](interactions.md))
- Responses are due **within 3 seconds**. For heavy work, `defer_interaction` and edit later
- Building buttons / selects / modals: [Components](components.md)

## 5. Staying connected (Gateway)

A bot that replies `pong` to `!ping`.

```perl
use FindBin;
use lib "$FindBin::Bin/lib";
use Disperl::Config qw(load_dotenv);
use Disperl::Client;
use Disperl::Gateway;

load_dotenv("$FindBin::Bin/.env");

my $client = Disperl::Client->new(token => $ENV{DISCORD_TOKEN});

# the callback uses $gw, so declare it first
my $gw;
$gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => [qw(GUILDS GUILD_MESSAGES MESSAGE_CONTENT)],
    on_ready => sub {
        my $user = $gw->user;    # after READY the bot's own user is available
        print "ready: $user->{username}\n";
    },
    on_message => sub {
        my ($msg) = @_;
        return if $msg->{author}{bot};    # ignore the bot itself

        if ($msg->{content} =~ /^!ping\z/) {
            $client->send_message($msg->{channel_id}, 'pong');
        }
    },
    on_error => sub {
        my ($err) = @_;
        warn "gateway: $err->{message}\n";
    },
);

$gw->run;    # blocks until stop() is called
```

- Omitting `intents` gives `GUILDS | GUILD_MESSAGES` (message bodies will not arrive)
- `MESSAGE_CONTENT` / `GUILD_MEMBERS` / `GUILD_PRESENCES` are **Privileged Intents**.
  Enable them in the Developer Portal's Bot settings
- Reconnection, heartbeat, and zombie detection are automatic. Settings: [Gateway](gateway.md)
- For a quick local trial, the CLI's `perl test.pl watch` also works ([CLI](cli.md))

## 6. Slash commands

Register a guild command and answer `/ping`.

```perl
my $me     = $client->get_current_user or die "check your token\n";
my $app_id = $ENV{DISCORD_APPLICATION_ID} // $me->{id};    # same as the user ID for bots
my $guild_id = '345678901234567890';

$client->register_guild_commands($app_id, $guild_id, [
    { name => 'ping', description => 'replies pong' },
]);
```

Receive and respond in the Gateway's `on_command`.

```perl
on_command => sub {
    my ($i) = @_;

    if ($i->{data}{name} eq 'ping') {
        $client->reply_interaction($i->{id}, $i->{token}, 'pong', ephemeral => 1);
    }
},
```

- Guild commands apply instantly; global ones (`register_global_commands`) take up to an hour
- For `options` and autocomplete see [Interactions](interactions.md)
- To build definitions and sync only differences see [Command builders](commands.md)
- To route commands, buttons, and modals together see [Router](router.md)

## 7. When things go wrong

| Symptom | What to check |
|---|---|
| You get `401` | `DISCORD_TOKEN` in `.env` (does it include `Bot `?) |
| You get `403` | Channel permissions. `perl test.pl check` shows a permissions NG |
| Channel not found | `DISCORD_CHANNEL_ID` and whether the bot joined |
| Message bodies are empty | Did you enable `MESSAGE_CONTENT` (Privileged Intent)? |
| `429` appears | disperl retries automatically. If frequent, review your send interval |
| "The application didn't respond" | The 3-second rule. Use `defer_interaction` |

See [Troubleshooting](troubleshooting.md) for more; the CLI list is in [CLI](cli.md).

## Related pages

- Runnable samples: `examples/` in the repository
- [Cookbook](cookbook.md)
- [Client](client.md)
- [Gateway](gateway.md)
- [Interactions](interactions.md)
- [Command builders](commands.md)
- [Router](router.md)
- [Components](components.md)
- [Troubleshooting](troubleshooting.md)
