# HTTP interactions (Interactions Endpoint URL)

Receives interactions through the **Interactions Endpoint URL** that Discord
POSTs to — no Gateway needed. `Disperl::HttpInteractions` handles Ed25519
signature verification and answering PING (type 1).

## Table of contents

- [How it works](#how-it-works)
- [Minimal setup](#minimal-setup)
- [Combining with Disperl::Router](#combining-with-disperlrouter)
- [Using an existing HTTP server](#using-an-existing-http-server)
- [Methods](#methods)
- [HTTP response mapping](#http-response-mapping)
- [Preparing a public URL](#preparing-a-public-url)
- [Security](#security)
- [CLI](#cli)
- [Related pages](#related-pages)

## How it works

Once you set the Interactions Endpoint URL in the Developer Portal, Discord
POSTs with:

- Header `X-Signature-Ed25519` (128 hex chars of signature)
- Header `X-Signature-Timestamp` (Unix seconds of the send time)
- A body that is the same JSON as the Gateway's `INTERACTION_CREATE` `d`

The signature verifies **`X-Signature-Timestamp` + body** with your app's
Public Key. When registering the endpoint, `{"type":1}` (PING) is sent, and
answering `{"type":1}` activates it.

- **The HTTP server part runs on core modules only**
  (`IO::Socket::INET` / `IO::Select` — even `IO::Socket::SSL` used by the
  Gateway is not needed)
- Signature verification needs `Crypt::PK::Ed25519` (bundled with CryptX).
  Without it, `handle` returns 500 and `last_error` holds
  `{ error => 'no_engine' }`. Install with `cpanm CryptX`
- Passing a code reference as `verifier` replaces the verification
  (a pure-Perl Ed25519 is possible but takes seconds to verify — not
  recommended given Discord's 3-second rule)

## Minimal setup

```perl
use Disperl::HttpInteractions;

my $http = Disperl::HttpInteractions->new(
    public_key => $ENV{DISCORD_PUBLIC_KEY},   # the Portal's Public Key (64 hex chars)
);

# listen with the built-in server
$http->run(
    host     => '127.0.0.1',
    port     => 8080,
    on_ready => sub { print "listening: $_[0]\n" },
);
```

That alone passes the endpoint registration check (PING → PONG).

## Combining with Disperl::Router

Passing `router` forwards non-PING interactions straight to the router.
Handler responses go over REST (interaction token) just like with the
[Gateway](gateway.md), so a `Disperl::Client` is needed.

```perl
use Disperl::Client;
use Disperl::Router;
use Disperl::HttpInteractions;

my $client = Disperl::Client->new(token => $ENV{DISCORD_TOKEN});

my $router = Disperl::Router->new(client => $client);
$router->command('hello' => sub {
    my ($ctx) = @_;
    $ctx->reply('Hello!', ephemeral => 1);
});

my $http = Disperl::HttpInteractions->new(
    public_key => $ENV{DISCORD_PUBLIC_KEY},
    router     => $router,
);

$http->run(port => 8080);
```

- Router responses go over REST, so the HTTP response is a `204` (accepted)
- Because of the 3-second rule, defer with `$ctx->defer` before heavy work
- Autocomplete (type 4) is also answered over REST

Without `router`, use the `on_interaction` callback. Returning a hash
reference sends it **directly as the HTTP response body** (the fastest path).

```perl
my $http = Disperl::HttpInteractions->new(
    public_key => $ENV{DISCORD_PUBLIC_KEY},
    on_interaction => sub {
        my ($payload) = @_;
        return { type => 4, data => { content => 'pong' } }
            if $payload->{type} == 2
                && $payload->{data}{name} eq 'ping';
        return undef;    # undef means 204 (no response)
    },
);
```

## Using an existing HTTP server

`handle` returns a response in a form usable from HTTP frameworks. Leave only
signature verification to this module and let Plack or a cloud function do the
serving. A working PSGI example is in `examples/interaction_endpoint.psgi`
(`plackup examples/interaction_endpoint.psgi`).

```perl
my $res = $http->handle(
    signature => $headers{'x-signature-ed25519'},
    timestamp => $headers{'x-signature-timestamp'},
    body      => $body,          # raw bytes
);

# $res = {
#     status  => 200,
#     reason  => 'OK',
#     headers => { 'Content-Type' => 'application/json' },
#     content => '{"type":1}',
# }
```

- Passing a **decoded string** as `body` treats it as UTF-8 bytes
- The signed content is "the `timestamp` string + the `body` bytes"

## Methods

| Method | Returns | Description |
|---|---|---|
| `new(%opts)` | object | `public_key` required |
| `verify($sig, $ts, $body)` | `0` / `1` | Verify a signature |
| `handle(%req)` | hash | An HTTP response (`status` / `reason` / `headers` / `content`) |
| `listen(%opts)` | `$self` | Start listening (does not accept yet) |
| `serve_once(%opts)` | `0` / `1` | Accept and process one request (tests / custom loops) |
| `run(%opts)` | `$self` | Enter the accept loop |
| `stop()` | `$self` | Stop the loop |
| `port` / `url` | value | Port / URL after `listen` |
| `running` | `0` / `1` | Whether the loop is running |
| `last_error` | hash | The latest error (`error` / `message`) |
| `last_type` | value | The last processed interaction's type |

`new` options:

| Option | Default | Description |
|---|---|---|
| `public_key` | (required) | Public Key. 64 hex chars; case and whitespace normalized |
| `router` | none | A `Disperl::Router`; non-PING interactions are delegated |
| `on_interaction` | none | Callback used when no router is given |
| `on_ping` | none | Called on PING; returning a hash overrides the response |
| `on_error` | none | Handler error notices `($message, $payload)` |
| `verifier` | none | Replace verification `($sig_bytes, $message) → bool` |
| `engine` | `auto` | `auto` / `cryptx` |
| `max_body` | 1048576 | Body limit in bytes; over it returns 413 |
| `max_timestamp_age` | none (off) | Seconds; stale / future timestamps become 401 (replay protection) |

`run` / `listen` options:

| Option | Default | Description |
|---|---|---|
| `host` | `127.0.0.1` | Listen address |
| `port` | `8080` | Port; `0` auto-assigns (read via `port`) |
| `backlog` | `5` | Connection backlog |
| `on_ready` | none | On listen start `($url)` |
| `on_request` | none | Per request `({ method, path, status, interaction_type, seconds })` |
| `max_requests` | none | When set, `run` returns after N requests (for tests) |

## HTTP response mapping

| Situation | status | body |
|---|---|---|
| PING (type 1) | 200 | `{"type":1}` (Webhook Events PING is type 0 → 204. [Webhook Events](event-webhooks.md)) |
| Router / callback gives no response | 204 | none |
| `on_interaction` returned a hash | 200 | That JSON |
| Malformed signature / verification failed | 401 | `{"error":"..."}` |
| Stale timestamp (with `max_timestamp_age`) | 401 | `{"error":"stale_timestamp"}` |
| Non-JSON body | 400 | `{"error":"invalid_json"}` |
| Body too large | 413 | text |
| Non-POST method | 405 | text |
| No verification engine / internal error | 500 | `{"error":"no_engine"}` etc. |

`last_error`'s `error` is one of `invalid_signature` / `invalid_timestamp` /
`stale_timestamp` / `signature_mismatch` / `no_engine` / `invalid_json` /
`body_too_large` / `handler_error`.

## Preparing a public URL

The Interactions Endpoint URL must be a **public HTTPS URL** (HTTPS on a
non-standard port only is not allowed). Use a tunnel to try locally.

```sh
# example: expose 8080 with cloudflared
cloudflared tunnel --url http://127.0.0.1:8080
```

Register the printed `https://...trycloudflare.com` as the Developer Portal's
"Interactions Endpoint URL"; a PING arrives when you save.

> Once the endpoint is set, **it cannot be combined with the Gateway**
> (one or the other). Switching may take a few minutes to propagate.

## Security

- Signature verification is mandatory. Do not process requests that fail it
  (`handle` returns 401 automatically)
- The public key is not a secret, but manage it together with the endpoint URL
- If replay is a concern, set something like `max_timestamp_age => 300`
- Do not set `max_body` larger than needed (DoS protection)
- The built-in server processes one request at a time. For high traffic in
  production, pair `handle` with Plack or another HTTP server

## CLI

```sh
perl test.pl http-interactions <public-key> [--port 8080] [--host 127.0.0.1]
```

- The public key can also come from `.env`'s `DISCORD_PUBLIC_KEY`
- With `DISCORD_TOKEN` set, answers a `/ping` command over REST
- A runnable sample is in `examples/http_interactions.pl`

## Related pages

- [Interactions](interactions.md)
- [Router](router.md)
- [Webhook Events](event-webhooks.md)
- [Client](client.md)
- [Applications](applications.md)
