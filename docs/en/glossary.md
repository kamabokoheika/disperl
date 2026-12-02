# Glossary

Common Discord bot development terms, together with how disperl handles them.

## Table of contents

- [Activity](#activity)
- [API version](#api-version)
- [Application ID](#application-id)
- [Audit Log](#audit-log)
- [AutoMod](#automod)
- [Bucket (rate limit)](#bucket-rate-limit)
- [Capabilities](#capabilities)
- [Command (application command)](#command-application-command)
- [Component](#component)
- [Defer](#defer)
- [Ed25519 (signature verification)](#ed25519-signature-verification)
- [Embed](#embed)
- [Entitlement / SKU / Subscription](#entitlement--sku--subscription)
- [Ephemeral](#ephemeral)
- [Followup](#followup)
- [Gateway](#gateway)
- [Heartbeat](#heartbeat)
- [Identify and Resume](#identify-and-resume)
- [Intent (Privileged Intent)](#intent-privileged-intent)
- [Interaction](#interaction)
- [Interactions Endpoint URL](#interactions-endpoint-url)
- [Major parameter](#major-parameter)
- [Member Chunking](#member-chunking)
- [Multipart / MIME](#multipart--mime)
- [Nonce](#nonce)
- [OAuth2 (Bot vs Bearer)](#oauth2-bot-vs-bearer)
- [Poll](#poll)
- [Rate Limit (429)](#rate-limit-429)
- [Shard](#shard)
- [Snowflake](#snowflake)
- [Thread](#thread)
- [Webhook](#webhook)
- [Webhook Events](#webhook-events)
- [Widget](#widget)
- [Zombie connection](#zombie-connection)
- [Related pages](#related-pages)

## Activity

The "Playing ..." style display in the profile. Used together with a status
(online / idle / dnd / invisible).

```perl
$gw->set_presence(status => 'idle', activity => 'working');
```

See [Gateway presence](gateway.md#presence).

## API version

The Discord API version. disperl uses **v10** for both REST and Gateway.
Only some OAuth2 endpoints use the version-less base (`https://discord.com/api`).

## Application ID

The application's identifier. For bots it equals **the bot's user ID**. Used
for interaction responses, command registration, Entitlements, etc. If
`DISCORD_APPLICATION_ID` is unset, disperl's CLI uses the bot's user ID.

## Audit Log

The moderation record of who did what. Fetching requires `VIEW_AUDIT_LOG`.

```perl
my $log = $client->get_guild_audit_log($guild_id, action_type => 'MEMBER_KICK');
```

Name conversions via `Disperl::AuditLog`; paging via `each_audit_log_entry`.
Details in [Audit log](audit-log.md).

## AutoMod

The system that reacts automatically to keywords, spam, mentions, etc. Rule
CRUD via `get_guild_automod_rules` / `create_guild_automod_rule` etc.; type
validation by `Disperl::AutoMod` ([AutoMod](automod.md)).

## Bucket (rate limit)

A rate-limit bucket. Discord returns `X-RateLimit-Bucket` per route, and
disperl tracks remaining quota per bucket, waiting in advance.
See [Client rate limits](client.md).

## Capabilities

Extra features available on the Gateway connection (like `CHANNEL_OBFUSCATION`).
Set with `capabilities => [...]` and read via `$gw->capabilities`.

## Command (application command)

A slash command.

- **Guild commands**: `register_guild_commands` (instant)
- **Global commands**: `register_global_commands` (up to an hour to propagate)
- **Single operations**: `create_guild_command` / `edit_guild_command` / `delete_guild_command`

Details in [Interactions](interactions.md).

## Component

An interactive part of a message. Traditional components — buttons (type 2),
selects (types 3, 5–8) — plus **Components V2** (Container / Section etc.).
Assembled with `Disperl::Components` ([Components](components.md)).

## Defer

A response (type 5) that first answers "thinking..." and extends the 3-second rule.

```perl
$client->defer_interaction($i->{id}, $i->{token});
$client->edit_interaction_response($app_id, $i->{token}, 'here is the result');
```

## Ed25519 (signature verification)

The signature on Discord's HTTP requests
([HTTP interactions](http-interactions.md) /
[Webhook Events](event-webhooks.md)). It verifies
`X-Signature-Timestamp` + the raw body with the app's **Public Key**.

- The Public Key is **public information** shown in the Developer Portal (it cannot forge requests)
- Verification uses `Crypt::PK::Ed25519` (CryptX)
- Requests with invalid signatures get a 401 (accepting them removes the endpoint)

## Embed

An embedded card with title, description, fields, etc. Sent with
`send_message(..., { embeds => [...] })`. Limits (10 embeds / 6,000 total
chars) are in [Limits](limits.md).

## Entitlement / SKU / Subscription

Monetization terms.

- **SKU**: the sellable unit (the app's purchasable item)
- **Entitlement**: a user's granted right (purchase / gift)
- **Subscription**: a recurring purchase of a SKU

Details in [Entitlements / SKU](entitlements.md).

## Ephemeral

A response visible only to the invoker (flags 64).
Specify like `reply_interaction(..., ephemeral => 1)`.

## Followup

An additional message sent after deferring (`create_followup_message`).
The original response (`@original`) is edited with `edit_interaction_response`.

## Gateway

The WebSocket connection for event delivery. `Disperl::Gateway` handles
Identify / Resume / Heartbeat / auto-reconnect together. Details in
[Gateway](gateway.md).

## Heartbeat

A signal (op 1) checking the connection is alive. disperl sends it
automatically and reconnects as a zombie connection when no ACK arrives.

## Identify and Resume

The Gateway connection start (Identify, op 2) and resumption (Resume, op 6).
When Resume fails, it re-Identifies as a new session.

## Intent (Privileged Intent)

A bitmask selecting which events to subscribe to.

```perl
my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => [qw(GUILDS GUILD_MESSAGES MESSAGE_CONTENT)],
);
```

`MESSAGE_CONTENT` / `GUILD_MEMBERS` / `GUILD_PRESENCES` are **Privileged
Intents**; without enabling them in the Developer Portal's Bot settings, the
connection errors.

## Interaction

The received data for a command execution, button click, modal submit, etc.
Responses use **ID + token**, so no public HTTP server is needed
([Interactions](interactions.md)).

## Interactions Endpoint URL

A setting to receive interactions at a **public HTTPS URL** instead of the
Gateway. Answering the PING (type 1) with `{"type":1}` activates it. Cannot be
combined with the Gateway. Details in [HTTP interactions](http-interactions.md).

## Major parameter

The ID that separates rate-limit buckets: channel ID / guild ID / webhook ID /
interactions (ID + token). "A different channel means a different bucket" is
the right mental model.

## Member Chunking

The mechanism to receive members in bulk via the `GUILD_MEMBERS` event.
Request with `$gw->request_guild_members($guild_id, ...)` (op 8).

## Multipart / MIME

The format for file attachments. disperl assembles `multipart/form-data` by
hand. MIME is guessed from the extension and can be overridden with
`content_type` ([Message attachments](messages.md#attachments)).

## Nonce

A value attached for message deduplication (up to 25 chars).
Combined with `enforce_nonce => 1`.

## OAuth2 (Bot vs Bearer)

There are two tokens.

- **Bot token**: sent with a `Bot ` prefix. For bot endpoints
- **Bearer token**: user-delegated. Used for `users/@me`-style endpoints and role connections

Two ways to get them:

- **Client credentials**: an app token. `get_client_credentials_token` / `revoke_token`
- **Authorization code + PKCE**: obtain a token with user consent.
  `Disperl::OAuth2`'s `authorize_url` / `exchange_code`

Details in [OAuth2](oauth2.md).

## Poll

Discord's native poll. Create with `poll => { question => ..., answers => [...] }`,
end with `end_poll`, fetch voters with `get_poll_answer_voters`.

## Rate Limit (429)

The response when exceeding rate limits. disperl waits `retry-after` (or the
body's `retry_after`) and retries automatically. Global limits are handled
too; 5xx retries with exponential backoff ([Client](client.md)).

## Shard

Splitting many guilds across multiple connections. Specify with
`shard => [ $id, $count ]`. The recommended shard count comes from
`get_gateway_bot`.

## Snowflake

Discord's ID format (a 64-bit integer as a string). The high bits hold the
creation time, so the rough date is derivable.

```perl
my $ms = ($id >> 22) + 1420070400000;
```

## Thread

A conversation branching from a message. Public / private / announcement kinds.
Created with `create_thread` / `create_thread_from_message`
([Threads](threads.md)).

## Webhook

A URL + token that posts directly into a channel. Execution needs no
Authorization header, so it is handy for external service integrations
([Webhooks](webhooks.md)).

## Webhook Events

The mechanism to receive app installs, Entitlement changes, etc. over HTTP
without the Gateway. Answering the PING (type 0) with **204** activates it.
Details in [Webhook Events](event-webhooks.md).

## Widget

The guild's public widget. Get / modify with `get_guild_widget` /
`get_guild_widget_json` / `get_guild_widget_image`.

## Zombie connection

A "dead" connection whose Heartbeat never gets an ACK. disperl detects it,
disconnects, and reconnects ([Gateway reconnection](gateway.md#reconnection)).

## Related pages

- [Tutorial](tutorial.md)
- [Cookbook](cookbook.md)
- [Client](client.md)
- [Gateway](gateway.md)
- [Limits](limits.md)
- [Troubleshooting](troubleshooting.md)
