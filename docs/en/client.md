# Disperl::Client

A client for the Discord REST API. No additional modules required (core only);
rate limiting, retries, and multipart attachments are built in.

## Table of contents

- [Constructor](#constructor)
- [Return values and errors](#return-values-and-errors)
- [Rate limits and retries](#rate-limits-and-retries)
- [Message operations](#message-operations)
- [Reactions / typing](#reactions--typing)
- [Pinning](#pinning)
- [Bulk delete](#bulk-delete)
- [Gateway information](#gateway-information)
- [Related pages](#related-pages)

## Constructor

```perl
my $client = Disperl::Client->new(
    token => $ENV{DISCORD_TOKEN},    # do not add the "Bot " prefix
);
```

| Argument | Default | Description |
|---|---|---|
| `token` | (required) | Bot token. The `Bot ` prefix is added automatically |
| `ua` | `HTTP::Tiny` | Replaceable (for tests) |
| `timeout` | `10` | Per-request timeout in seconds. Ignored when `ua` is passed |
| `max_retries` | `2` | Max retries for 429 / 5xx / 599. `0` disables |
| `retry_backoff` | `1` | Base seconds for the 5xx / 599 exponential backoff (`retry_backoff * 2^attempt`) |
| `max_retry_delay` | `30` | Upper bound of the 5xx / 599 wait (seconds) |
| `sleep` | `sub { sleep $_[0] }` | Wait hook (for tests) |
| `on_error` | `warn` if unset | `sub { my ($err) = @_ }`. Pass `sub {}` for silence |
| `allowed_mentions` | `{ parse => [] }` | By default mentions are not resolved. `undef` restores Discord's default |

The default User-Agent:

```
DiscordBot (https://github.com/kamabokoheika/disperl, 1.0)
```

Passing `allowed_mentions => undef` explicitly restores Discord's default
(resolving `@everyone` etc.) for that client. To change per call, pass
`allowed_mentions` in each method's `%opts`.

## Return values and errors

Successful shapes fall into three kinds, per method.

| Shape | Examples |
|---|---|
| Hash reference | `send_message` / `get_message` / `get_webhook` … |
| Array reference | `get_messages` / `get_guild_channels` / `get_reactions` … |
| `1` | `delete_message` / `add_reaction` / `pin_message` … (204 No Content) |

On failure it returns `undef` and `last_error` holds the details.

```perl
my $message = $client->send_message($channel, '...');
if (!$message) {
    my $err = $client->last_error;    # { status, code, message }
    warn "$err->{status} $err->{code} $err->{message}\n";
}
```

| Key | Content |
|---|---|
| `status` | HTTP status (e.g. `404`) |
| `code` | Discord error code (e.g. `10008`) |
| `message` | Discord's message. Falls back to the response body, then the HTTP reason |
| `errors` | Validation error details (only when Discord returns `errors`) |
| `retry_after` | Only for 429. Seconds to wait |
| `global` | Only for 429. `1` when it is a global limit |

`last_error` **resets to `undef` on the next success** — read it right after a failure.
Discord-side errors are also passed to `on_error` (default `warn`); `sub {}` silences it.
Even if `on_error` itself dies, the caller is not stopped (a warning is logged and it continues).

For non-JSON failures such as connection errors, the response body
(e.g. `Could not connect...`) goes into `message`.

> **Local validation errors (missing arguments, limit violations) `die`.**
> Note that this is different from API errors (`undef` + `last_error`).

### ID and token validation

Values embedded into URLs are checked for character classes before sending
(violations `die`).

| Target | Rule |
|---|---|
| IDs (channel / guild / member / role / webhook / app, etc.) | digits only (`@me` where allowed) |
| Webhook / interaction tokens | `A-Z` `a-z` `0-9` `_` `-` `.` only |

```perl
$client->send_message('abc', 'x');           # die: invalid channels id in URL
$client->get_guild_member('111', 'kama');    # die: invalid members id in URL
```

This prevents requests flying to unintended endpoints when user input is
passed straight through as an ID.

## Rate limits and retries

Discord's limits work per bucket (`X-RateLimit-Bucket`) plus a major parameter.

- The major parameters are the **channel ID / guild ID / webhook ID**; other channels have their own bucket
- Interactions (`/interactions/...`) are bucketed per **interaction ID + token**
- The same bucket is treated differently per route (`GET` vs `POST`, etc.)
- When `X-RateLimit-Remaining: 0`, the next request waits `X-RateLimit-Reset-After` seconds
- 429 waits `retry_after` seconds and retries; once the cap is reached the bucket closes and the next request waits
- `Retry-After` supports both seconds and HTTP-date formats
- 429 with `X-RateLimit-Global` affects all routes (recorded even when retrying)
- Responses without `X-RateLimit-Bucket` make the whole client wait

Retry targets and waits:

| Response | Wait | Retry |
|---|---|---|
| 429 | `retry_after` (or `Retry-After`, or 1 second) | yes (up to `max_retries`) |
| 5xx | `retry_backoff * 2^attempt` (capped at `max_retry_delay`) | yes (up to `max_retries`) |
| 599 (connection failure / timeout) | same exponential backoff as 5xx | yes (up to `max_retries`) |
| other 4xx | — | no |

The `sleep` hook is used for waiting, so tests can make it 0 seconds.

## Message operations

```perl
$client->send_message($channel_id, $content);
$client->send_message($channel_id, $content, \%opts);
$client->edit_message($channel_id, $message_id, $content, \%opts);
```

| Method | On success | Description |
|---|---|---|
| `send_message($channel_id, $content, \%opts)` | message | Send |
| `edit_message($channel_id, $message_id, $content, \%opts)` | message | Edit |
| `delete_message($channel_id, $message_id)` | `1` | Delete (204) |
| `get_message($channel_id, $message_id)` | message | Fetch one |
| `get_messages($channel_id, %opts)` | array | History (newest first) |

For `send_message` / `edit_message` `%opts` and validation see
[Messages](messages.md).

Options for `get_messages`:

| Key | Description |
|---|---|
| `limit` | `1..100` (default is Discord's own = 50) |
| `before` / `after` / `around` | message IDs |

```perl
my $msgs = $client->get_messages($channel, limit => 20);
```

- Content over 2,000 characters **dies before sending**
- Content is sent as UTF-8 bytes (non-ASCII fine)
- Deleting a missing message returns `404` / code `10008`

## Reactions / typing

| Method | On success | Description |
|---|---|---|
| `send_typing($channel_id)` | `1` | Show "typing..." |
| `add_reaction($channel_id, $message_id, $emoji)` | `1` | Add a reaction |
| `remove_reaction($channel_id, $message_id, $emoji)` | `1` | Remove your own reaction |
| `get_reactions($channel_id, $message_id, $emoji, %opts)` | array of users | `limit` (Discord caps at 100) / `after` |
| `delete_all_reactions($channel_id, $message_id)` | `1` | Remove all reactions |
| `delete_emoji_reactions($channel_id, $message_id, $emoji)` | `1` | Remove all reactions of one emoji |
| `delete_user_reaction($channel_id, $message_id, $emoji, $user_id)` | `1` | Remove one user's reaction |

```perl
$client->add_reaction($channel, $message_id, "\x{2705}");         # ✅
$client->add_reaction($channel, $message_id, 'custom:123456789');  # custom emoji is name:id

$client->delete_emoji_reactions($channel, $message_id, "\x{2705}");
$client->delete_user_reaction($channel, $message_id, "\x{2705}", $user_id);
```

Emoji are URL-encoded automatically (the `:` in `name:id` stays).

### Publishing announcements

Messages in announcement channels can be published (crossposted) to
following channels.

```perl
my $published = $client->crosspost_message($channel, $message_id);
```

- Requires `MANAGE_MESSAGES` or being the author
- Calling it on a regular channel is an API error

## Pinning

| Method | On success | Description |
|---|---|---|
| `pin_message($channel_id, $message_id, %opts)` | `1` | Pin (requires `PIN_MESSAGES`). Supports `reason` |
| `unpin_message($channel_id, $message_id, %opts)` | `1` | Unpin. Supports `reason` |
| `get_channel_pins($channel_id, %opts)` | hash | `{ items => [ { pinned_at, message } ], has_more }`. `before` / `limit` (1–50) |
| `get_pinned_messages($channel_id, %opts)` | array | Legacy wrapper extracting `message` from `items` |

```perl
$client->pin_message($channel, $message_id, reason => 'important');
$client->unpin_message($channel, $message_id);

my $pins = $client->get_channel_pins($channel, limit => 50);
for my $pin (@{ $pins->{items} }) {
    print "$pin->{pinned_at}  $pin->{message}{id}\n";
}
```

> As of 2026, the old `GET/PUT/DELETE /channels/{id}/pins` is **deprecated**.
> This library uses the new `/channels/{id}/messages/pins`.

## Bulk delete

```perl
$client->bulk_delete_messages($channel, [ $id1, $id2, $id3 ]);
```

- 2–100 messages (`die` outside the range)
- Only messages **within 14 days** can be deleted (a Discord limit)
- Returns `1` on success

## Gateway information

Before connecting you can fetch the Gateway URL and the recommended shard count.

| Method | On success | Description |
|---|---|---|
| `get_gateway()` | hash | `GET /gateway`. Contains `url` |
| `get_gateway_bot()` | hash | `GET /gateway/bot`. Contains `shards` / `session_start_limit` |

```perl
my $info = $client->get_gateway_bot;
print "recommended shards: $info->{shards}\n";
print "sessions left: $info->{session_start_limit}{remaining}\n";

my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    shard   => [ 0, $info->{shards} ],
    url     => $info->{url},
);
```

- `session_start_limit` has `total` / `remaining` / `reset_after` (ms) / `max_concurrency`
- For shards see [Gateway](gateway.md#sharding)

## Related pages

- [Tutorial](tutorial.md)
- [Cookbook](cookbook.md)
- [Pagination](pagination.md)
- [Gateway](gateway.md)
- [Messages (embed / attachments / polls)](messages.md)
- [Interactions](interactions.md)
- [Webhooks](webhooks.md)
- [Limits](limits.md)
- [Troubleshooting](troubleshooting.md)
