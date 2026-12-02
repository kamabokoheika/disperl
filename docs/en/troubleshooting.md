# Troubleshooting

Organized so you can find the cause from the symptom.

## Table of contents

- [Cannot connect](#cannot-connect)
- [Voice](#voice)
- [Events not arriving / empty bodies](#events-not-arriving--empty-bodies)
- [Callback errors](#callback-errors)
- [Interactions failing](#interactions-failing)
- [API errors](#api-errors)
- [Webhooks](#webhooks)
- [Windows / display](#windows--display)
- [Verification commands](#verification-commands)
- [Related pages](#related-pages)

## Cannot connect

### `Can't load .../Net/SSLeay/SSLeay.xs.dll`

Strawberry Perl's `c\bin` is not in your PATH (the OpenSSL DLLs are needed).

```powershell
$root = "$env:LOCALAPPDATA\Programs\strawberry-perl"
$env:PATH = "$root\c\bin;$root\perl\bin;$root\perl\site\bin;$root\perl\vendor\bin;$env:PATH"
```

For a permanent fix, add it to your user PATH.

### `perl` not found

Perl is not installed or not in your PATH. Verify with `perl -v`.

### Gateway closes with 4004 / 4010–4014

- `4004`: bad token (check you are not passing it with the `Bot ` prefix)
- `4010`–`4014`: invalid intents, or unapproved Privileged Intents

These **do not reconnect** (`run` returns).

### Gateway closes with 4008

A rate limit. It waits `reconnect_delay` (default 5 seconds) and reconnects.
If it happens often, reduce your connection frequency.

### Closes immediately and reconnects repeatedly

- If Heartbeat ACKs are missing, it treats the connection as a zombie and reconnects
- Past `max_reconnects` (default 5), `run` returns. Check `on_error`'s content

## Voice

### voice WS closes with 4017

`4017` means "this channel requires E2EE (DAVE)". Since 2026-03, regular voice
channels enforce E2EE, so the connection drops immediately if you did not pass
`dave =>` to `Disperl::Voice->new`. See [Voice](voice.md).

### voice WS closes with 4006

Appears when `token` / `session_id` are stale. `VOICE_SERVER_UPDATE` can be
replaced right after joining, so use the latest values you received (the join
is done via the Gateway's op 4; wait for `VOICE_SERVER_UPDATE` before
`connect`).

## Events not arriving / empty bodies

### `$msg->{content}` is empty

`MESSAGE_CONTENT` (Privileged Intent) is disabled. Enable it in Developer
Portal → Bot → Privileged Gateway Intents, and add `MESSAGE_CONTENT` to
`intents` too.

```perl
intents => [qw(GUILDS GUILD_MESSAGES MESSAGE_CONTENT)],
```

### The member list is unavailable

Requires `GUILD_MEMBERS` (Privileged Intent).
`get_thread_members` is subject to the same limit.

### DM events don't arrive

Add intents like `DIRECT_MESSAGES` / `DIRECT_MESSAGE_REACTIONS`.

## Callback errors

### `Error in on_xxx callback: ...` appears

A callback `die`d. The connection is not cut and later events keep being
processed. Receive it in `on_error` and log the cause.

```perl
on_error => sub {
    my ($message) = @_;
    warn "[gateway] $message\n";
},
```

### Reconnecting repeatedly (`max_reconnects` reached)

- With bad tokens or intents it **does not reconnect** on `4004` / `4010`–`4014` (check `on_error`)
- On unstable networks it waits with exponential backoff (`error_backoff` / `max_backoff`)
- `Heartbeat ACK not received` is the zombie detection. If frequent, check the network

### Stuck in the handshake

`Timed out waiting for Hello (op 10)` means the initial Gateway exchange did
not complete within `timeout` seconds. Increase `timeout` behind proxies.

## Interactions failing

### "The application didn't respond" appears

The first response exceeded **3 seconds**. Call `defer_interaction` before the
slow work.

```perl
$client->defer_interaction($i->{id}, $i->{token});
# ... work ...
$client->edit_interaction_response($i->{application_id}, $i->{token}, 'result');
```

### `Unknown interaction` (10062)

- The token expired (interaction tokens are short-lived)
- You responded again to an already-answered interaction
- You used `reply_interaction` after `defer` (use `edit_interaction_response`)

### Button `custom_id` is missing

Look at `$i->{data}{custom_id}`. Select values are `$i->{data}{values}` (an array).

### Modal inputs are missing

`data.components` nests Label → Text Input.

```perl
my ($name) = map { $_->{component}{value} }
    grep { ($_->{component}{custom_id} // '') eq 'name' }
    @{ $i->{data}{components} || [] };
```

### Slash commands don't appear

- Guild registration is instant; global takes up to an hour
- Registration is a `PUT` (**full replacement**). Verify with `commands --list`
- Check the `applications.commands` scope is granted

## API errors

Look at `last_error`.

```perl
my $err = $client->last_error;   # { status, code, message }
```

| Symptom | Cause |
|---|---|
| `401` | Bad token |
| `403` / code `50001` | Missing permissions (Missing Access) |
| `404` / code `10008` | Message does not exist (deleted etc.) |
| `404` / code `10006` | Invalid / expired invite code |
| `429` | Rate limit; wait `retry_after` seconds (auto-retried) |
| `400` / code `50035` | Invalid payload (a format error that slipped past local validation) |

`last_error` **resets to `undef` on success**, so read it right after a failure.

### 429 keeps appearing

- After `max_retries` (default 2), that request fails
- The next request in the same bucket waits until `reset_at`
- Other channels / guilds are separate buckets (major parameter units)

## Webhooks

### I don't know the token

A webhook token **only appears in the creation response**. It cannot be
re-fetched. If lost, recreate the webhook.

### `channel_id cannot be changed with a webhook token`

`edit_webhook` with a token cannot change `channel_id`. Call it with bot auth
(without the token).

### I get 403

The bot needs the "Manage Webhooks" permission. For sending only,
`execute_webhook` works (no auth).

### I can't edit a message I sent

`edit_webhook_message` / `delete_webhook_message` need the webhook's `id` and
`token` plus the message ID. Pass `thread_id` for threads.

## Windows / display

### `Wide character in print`

A display-only issue. Configure the output to match the console code page.

```perl
binmode STDOUT, ':encoding(cp932)';
```

In the CLI, change it with `DISPERL_CONSOLE_ENCODING`.

### Japanese text is garbled

- The console code page and the output encoding don't match
- Try `chcp 65001` + `DISPERL_CONSOLE_ENCODING=UTF-8`
- For garbled arguments, check `DISPERL_ARG_ENCODING` (default cp932)

### `Can't open perl script ...`

Perl sometimes cannot open scripts from paths containing non-ASCII characters.
Clone into an ASCII-only path, or run through a junction.

### `HOME` not found

On Windows the `HOME` environment variable is normally unset. Use
`USERPROFILE`. `test.pl` resolves paths with `FindBin`, so it works without
`HOME`.

### `.env` cannot be read

- PowerShell's `>` redirection can produce UTF-16 → save as UTF-8 in an editor
- A BOM is tolerated, but no-BOM is recommended
- Real environment variables win (`.env` does not override them)

### Tests don't pass

```sh
prove -l t
```

- Check `perl` / `prove` are in your PATH
- No network is needed. If they fail, check the `ua` / `ws_class` replacements

## Verification commands

```sh
perl -v
perl -MIO::Socket::SSL -e "print qq(ok\n)"
perl test.pl check
perl test.pl history 5
prove -l t
```

## Related pages

- [Tutorial](tutorial.md)
- [Client](client.md)
- [Gateway](gateway.md)
- [Configuration](config.md)
