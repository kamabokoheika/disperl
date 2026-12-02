# Webhooks

Executing (sending with) webhooks, managing the webhooks themselves, and
working with messages sent by webhooks.

## Table of contents

- [Execution](#execution)
- [Management](#management)
- [Sent messages](#sent-messages)
- [Token handling](#token-handling)
- [Related pages](#related-pages)

## Execution

```perl
$client->execute_webhook($webhook_id, $webhook_token, 'notification',
    username => 'disperl');

# with attachments (up to 10)
$client->execute_webhook($webhook_id, $webhook_token, 'here is the log',
    files => [
        { filename => 'a.txt', data => "alpha\n" },
        { filename => 'b.png', data => $bytes, content_type => 'image/png' },
    ]);
```

Options for `execute_webhook($id, $token, $content, %opts)`:

| Key | Description |
|---|---|
| `username` | Override the display name |
| `avatar_url` | Override the avatar URL |
| `thread_name` | Create a new thread in forum / media channels |
| `thread_id` | Send into an existing thread |
| `files` | Array of `{ filename, data, content_type? }` (up to 10) |
| `wait` | Default `1`. With `0`, returns `1` immediately without waiting for the post |
| `with_components` | Set to `true` automatically when `components` is sent (`0` disables) |
| others | `content` / `embeds` / `components` / `allowed_mentions` |

- `wait=1` is added by default, so the sent message is returned
- With `wait => 0` it returns `1` (204)
- Sending `components` automatically adds the `with_components=true` query
  (without it **components are ignored on webhooks your app doesn't own**;
  you can also disable with `with_components => 0`)
- This endpoint sends **no Authorization header**

### Slack / GitHub compatible

You can send directly from existing Slack / GitHub integrations (the payload
follows each service's format).

```perl
# Slack compatible (text / username / attachments etc.)
$client->execute_slack_webhook($id, $token,
    { text => 'notification', username => 'disperl' });

# GitHub compatible (usable directly in a repo webhook)
$client->execute_github_webhook($id, $token, $github_payload);
```

| Method | Description |
|---|---|
| `execute_slack_webhook($id, $token, \%payload, %opts)` | POST to `/slack` |
| `execute_github_webhook($id, $token, \%payload, %opts)` | POST to `/github` |

- `%opts` is `wait` / `thread_id`
- Payloads are sent unvalidated, as-is

## Management

```perl
my $hook = $client->create_webhook($channel_id, name => 'notifier');
my $token = $hook->{token};    # only returned at creation

# avatar is a data URI, reason is the audit log reason (URL-encoded automatically)
my $with_avatar = $client->create_webhook(
    $channel_id,
    name   => 'notifier',
    avatar => 'data:image/png;base64,...',
    reason => 'created for testing',
);

my $channel_hooks = $client->get_channel_webhooks($channel_id);
my $guild_hooks   = $client->get_guild_webhooks($guild_id);

my $info     = $client->get_webhook($hook->{id});
my $by_token = $client->get_webhook($hook->{id}, token => $token);

$client->edit_webhook($hook->{id}, name => 'new name');
$client->edit_webhook($hook->{id}, token => $token, name => 'new name');
$client->delete_webhook($hook->{id});
$client->delete_webhook($hook->{id}, token => $token);
```

| Method | Description |
|---|---|
| `create_webhook($channel_id, %opts)` | `name` (required, up to 80 chars) / `avatar` (data URI) / `reason` |
| `get_channel_webhooks($channel_id)` | The channel's webhooks |
| `get_guild_webhooks($guild_id)` | The guild's webhooks |
| `get_webhook($id, %opts)` | Webhook info. With `token`, no auth |
| `edit_webhook($id, %opts)` | `name` / `avatar` / `channel_id` / `token` / `reason` |
| `delete_webhook($id, %opts)` | Delete. With `token`, no auth |

- Operations with `token` use `/webhooks/{id}/{token}` and send no Authorization header
- `edit_webhook` with `token` cannot change `channel_id` (`die`s before sending)
- `avatar => undef` removes the avatar
- `name` over 80 chars `die`s; `reason` over 512 chars `die`s
- Management (create / list / edit / delete) requires the bot's "Manage Webhooks" permission
- **The token only appears in the creation response.** It cannot be fetched
  later, so store it

## Sent messages

Messages sent by a webhook can be fetched, edited, and deleted with just the token.

```perl
my $msg = $client->get_webhook_message($id, $token, $message_id);
$client->edit_webhook_message($id, $token, $message_id, 'new body');
$client->delete_webhook_message($id, $token, $message_id);
```

| Method | Description |
|---|---|
| `get_webhook_message($id, $token, $message_id, %opts)` | Fetch. Supports `thread_id` |
| `edit_webhook_message($id, $token, $message_id, $content, %opts)` | Edit body / embeds / `files` |
| `delete_webhook_message($id, $token, $message_id, %opts)` | Delete. Supports `thread_id` |

- All of them require `id` and `token` (`die` otherwise)
- With `thread_id`, messages inside a thread are targeted
- Editing also supports multipart (`files` replaces the attachments)

## Token handling

| Operation | URL | Authorization header |
|---|---|---|
| `execute_webhook` | `/webhooks/{id}/{token}` | none |
| `get/edit/delete_webhook` (with token) | `/webhooks/{id}/{token}` | none |
| `get/edit/delete_webhook` (without token) | `/webhooks/{id}` | yes (bot) |
| `*_webhook_message` | `/webhooks/{id}/{token}/messages/...` | none |

## Related pages

- [Client](client.md)
- [Messages](messages.md)
- [Guilds / invites](guilds.md)
