# Webhook Events (HTTP event delivery)

Receives events through Discord's **Webhook Events** (`event_webhooks_url`) —
no Gateway needed. `Disperl::EventWebhooks` handles Ed25519 signature
verification and answering PING (type 0). The signature scheme is shared with
[HTTP interactions](http-interactions.md).

## Table of contents

- [How it works](#how-it-works)
- [Minimal setup](#minimal-setup)
- [Per-event-type handling](#per-event-type-handling)
- [Configuring subscriptions](#configuring-subscriptions)
- [Using an existing HTTP server](#using-an-existing-http-server)
- [Methods](#methods)
- [Event types](#event-types)
- [Receiving notes](#receiving-notes)
- [CLI](#cli)
- [Verifying in the real environment](#verifying-in-the-real-environment)
- [Related pages](#related-pages)

## How it works

Once you set the Webhook Events URL in the Developer Portal and subscribe to
events, Discord POSTs with:

- Header `X-Signature-Ed25519` (128 hex chars of signature)
- Header `X-Signature-Timestamp` (Unix seconds of the send time)
- A body that is the outer payload JSON

The signature verifies **`X-Signature-Timestamp` + body** with your app's
Public Key (the same scheme as interactions).

```json
{
  "version": 1,
  "application_id": "1234560123453231555",
  "type": 1,
  "event": {
    "type": "ENTITLEMENT_CREATE",
    "timestamp": "2026-11-21T12:00:00.000000+00:00",
    "data": { "...": "event-specific content" }
  }
}
```

- The outer `type` is `0` (PING) / `1` (event)
- **PING (type 0) is answered with a 204 and an empty body**
  (interaction PINGs expect `{"type":1}` back — don't mix them up)
- Events are also acknowledged within **3 seconds** with a 204 empty body
- Unacknowledged events retry with exponential backoff up to 10 minutes;
  continued failures stop the delivery
- Discord deliberately sends **requests with invalid signatures** as health
  checks. Answering 401 is correct (accepting them gets the endpoint removed)

## Minimal setup

```perl
use Disperl::EventWebhooks;

my $events = Disperl::EventWebhooks->new(
    public_key => $ENV{DISCORD_PUBLIC_KEY},   # the Portal's Public Key (64 hex chars)
);

# listen with the built-in server
$events->run(
    host     => '127.0.0.1',
    port     => 8080,
    on_ready => sub { print "listening: $_[0]\n" },
);
```

Signature verification and PING responses work even without registering
`on_event` (the catch-all) or `event(...)` (per type).

## Per-event-type handling

```perl
$events->event('ENTITLEMENT_CREATE' => sub {
    my ($data, $event, $payload) = @_;
    print "purchase: sku=$data->{sku_id} user=$data->{user_id}\n";
});

$events->event('*' => sub {
    my ($data, $event, $payload) = @_;
    print "unhandled: $event->{type}\n";
});
```

- The first argument is `event.data` (the event's content; `undef` when none)
- The second is `event` (`type` / `timestamp` / `data`)
- The third is the whole outer payload (`version` / `application_id` / `type`)
- Matching is **exact type → `'*'`**. The constructor's `on_event` is the
  fallback when nothing is registered at all
- Even if a handler dies, the acknowledgment stays 204 (notified via
  `on_error`; this avoids retry storms)

## Configuring subscriptions

Subscribe to the events you want via the Portal or the API.

```perl
$client->update_current_application(
    event_webhooks_url    => 'https://example.com/discord-events',
    event_webhooks_status => 2,      # 1 = disabled / 2 = enabled
    event_webhooks_types  => [
        'APPLICATION_AUTHORIZED',
        'ENTITLEMENT_CREATE',
        'ENTITLEMENT_UPDATE',
        'ENTITLEMENT_DELETE',
    ],
);
```

- The current settings are visible in `get_current_application`'s
  `event_webhooks_status` (`1` disabled / `2` enabled / `3` disabled by Discord)
  and `event_webhooks_types`
- When delivery stops, Discord notifies you by email and a System DM

## Using an existing HTTP server

`handle` returns a response usable from HTTP frameworks — the same shape as
[HTTP interactions](http-interactions.md#using-an-existing-http-server).

```perl
my $res = $events->handle(
    signature => $headers{'x-signature-ed25519'},
    timestamp => $headers{'x-signature-timestamp'},
    body      => $body,          # raw bytes
);

# both PING and events => { status => 204, reason => 'No Content', ... }
```

## Methods

| Method | Returns | Description |
|---|---|---|
| `new(%opts)` | object | `public_key` required |
| `verify($sig, $ts, $body)` | `0` / `1` | Verify a signature |
| `handle(%req)` | hash | An HTTP response (`status` / `reason` / `headers` / `content`) |
| `event($type => $handler)` | `$self` | Register a per-type handler (`'*'` allowed) |
| `event_types()` | array | Registered types |
| `listen(%opts)` / `serve_once(%opts)` / `run(%opts)` / `stop()` | — | The built-in server (shared with [HTTP interactions](http-interactions.md#methods)) |
| `last_error` | hash | The latest error (`error` / `message`) |
| `last_type` | value | The last outer type (`0` / `1`) or event type name |

`new` options (`verifier` / `engine` / `max_body` / `max_timestamp_age` /
`on_ready` / `on_request` and other server options are shared with
[HTTP interactions](http-interactions.md#methods)):

| Option | Default | Description |
|---|---|---|
| `public_key` | (required) | Public Key. 64 hex chars |
| `on_event` | none | The fallback for all events `($event, $payload)` |
| `on_ping` | none | Notified on PING `($payload)` |
| `on_error` | none | Handler error notices `($message, $payload)` |

- `router` / `on_interaction` are not available (passing them `die`s)
- Responses are always 204-style, so there is no inline-response mechanism

## Event types

| Type | When it fires |
|---|---|
| `APPLICATION_AUTHORIZED` | The app was installed to a user / server |
| `APPLICATION_DEAUTHORIZED` | A user revoked the authorization |
| `ENTITLEMENT_CREATE` | An Entitlement was created (a purchase etc.) |
| `ENTITLEMENT_UPDATE` | An Entitlement was updated (a subscription change etc.) |
| `ENTITLEMENT_DELETE` | An Entitlement was deleted (a refund etc.) |
| `QUEST_USER_ENROLLMENT` | A user enrolled in a Quest |
| `LOBBY_MESSAGE_CREATE` / `UPDATE` / `DELETE` | Lobby messages created / updated / deleted (Social SDK) |
| `GAME_DIRECT_MESSAGE_CREATE` / `UPDATE` / `DELETE` | Game DMs created / updated / deleted (Social SDK) |

- Entitlement events **also arrive on the Gateway**; de-duplicate if you
  receive both
- Lobby / game DM events arrive **only via Webhook Events**

## Receiving notes

- **Events arrive out of order and with retries.** Process them idempotently
  (e.g. use `event.type` + `event.timestamp` + `data.id` as the dedup key)
- To answer 204 within 3 seconds, **queue heavy work and do it later**
- If `event_webhooks_status` becomes `3`, Discord has stopped the delivery
- Both PING and event responses are **204 with an empty body**
  (interaction PINGs expect `200` + `{"type":1}` — don't mix them up)

## CLI

```sh
perl test.pl event-webhooks <public-key> [--port 8080] [--host 127.0.0.1]
```

- The public key can also come from `.env`'s `DISCORD_PUBLIC_KEY`
- Received events are printed to the log
- A runnable sample is in `examples/event_webhooks.pl`

## Verifying in the real environment

Steps to verify the whole flow in production-like conditions.

1. Start the server

   ```sh
   perl test.pl event-webhooks        # uses DISCORD_PUBLIC_KEY from .env
   ```

2. Expose it via a tunnel (e.g. a cloudflared quick tunnel)

   ```sh
   cloudflared tunnel --url http://127.0.0.1:8080
   ```

3. In the **Developer Portal** → your app → the **Events** page, set the
   printed URL, subscribe to an event (e.g. `APPLICATION_AUTHORIZED`), and
   **save**

   - On save a PING (type 0) arrives; if you see
     `PING を受信しました（204 を返します）` (received a PING; answering 204),
     activation succeeded
   - A single 401 appears just before — that is Discord's deliberate
     **invalid-signature health check** (see [Receiving notes](#receiving-notes))

4. Trigger events

   - `APPLICATION_AUTHORIZED`: install the app from Portal → **Installation**'s
     Guild Install link (it may not fire for already-installed servers; remove
     and reinstall in that case)
   - Entitlement events: require a SKU (`perl test.pl entitlement-test-create`;
     apps without a SKU cannot fire them)

5. When done, clear the Portal's URL (avoids confusion when using the Gateway)

- You can verify the PING without a token (event handling does not need
  `Disperl::Client`)
- If it doesn't work, first check the Portal's **subscription settings** and
  the **saved URL** (`event_webhooks_status`)

## Related pages

- [HTTP interactions](http-interactions.md)
- [Applications](applications.md)
- [Entitlements / SKU](entitlements.md)
- [Gateway](gateway.md)
