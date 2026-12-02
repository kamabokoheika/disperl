# App info / command permissions / guild widget

Application information, slash command permission overwrites, and the guild
widget / preview / vanity URL.

## Table of contents

- [App info](#app-info)
- [Command permissions](#command-permissions)
- [Guild widget](#guild-widget)
- [Preview and vanity URL](#preview-and-vanity-url)
- [Disperl::Commands](#disperlcommands)
- [Related pages](#related-pages)

## App info

```perl
my $app = $client->get_current_application;    # GET /applications/@me
print "$app->{name} ($app->{id})\n";

my $public = $client->get_application($application_id);

# change app settings (some require app owner / team permissions)
$client->update_current_application(
    description => 'description',
    tags        => [ 'bot', 'utility' ],
    icon        => 'icon.png',
    custom_install_url => 'https://example.com/install',
);
```

| Method | Returns | Description |
|---|---|---|
| `get_current_application()` | hash | The bot's own app info |
| `get_application($application_id)` | hash | An app's public info (no auth) |
| `update_current_application(%opts)` | hash | `description` / `tags` / `icon` / `cover_image` / `custom_install_url` / `role_connections_verification_url` / `interactions_endpoint_url` / `event_webhooks_url` / `event_webhooks_status` / `event_webhooks_types` / `flags` / `install_params` / `integration_types_config` |

- `description` up to 400 chars; `tags` an array (up to 5)
- `icon` / `cover_image` take a file path or data URI; `undef` clears
- `event_webhooks_status` is `1` (disabled) / `2` (enabled)
- Setting `interactions_endpoint_url` lets you receive interactions over HTTP
  instead of the Gateway ([HTTP interactions](http-interactions.md))
- `event_webhooks_url` / `event_webhooks_status` / `event_webhooks_types`
  subscribe to Webhook Events ([Webhook Events](event-webhooks.md))

### Activities

Helpers for embedded apps (Activities).

```perl
my $instance = $client->get_application_activity_instance($app_id, $instance_id);
print "$instance->{location}{kind}\n";

# launch an Activity from an Entry Point command (type 12)
$client->launch_activity_interaction($interaction_id, $token);
```

| Method | Returns | Description |
|---|---|---|
| `get_application_activity_instance($app_id, $instance_id)` | hash | Instance info (`location` / `users` etc.) |
| `launch_activity_interaction($id, $token)` | `1` | Response type `12` (`LAUNCH_ACTIVITY`) |

The application ID is the same as the bot's user ID
(the CLI uses `DISCORD_APPLICATION_ID` or the bot's user ID).

## Command permissions

Per guild, you can restrict which roles / users / channels may use a slash
command.

```perl
# list (whole app)
my $list = $client->get_guild_command_permissions($app_id, $guild_id);

# one command's overwrites
my $perms = $client->get_application_command_permissions($app_id, $guild_id, $command_id);

# set (full replacement)
$client->edit_application_command_permissions($app_id, $guild_id, $command_id, [
    { id => $role_id,    type => 'role',    permission => 1 },   # allow
    { id => $user_id,    type => 'user',    permission => 0 },   # deny
    { id => $channel_id, type => 'channel', permission => 1 },
]);
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_command_permissions($app_id, $guild_id)` | array | Overwrite list |
| `get_application_command_permissions($app_id, $guild_id, $command_id)` | hash | One command's overwrites |
| `edit_application_command_permissions($app_id, $guild_id, $command_id, $permissions)` | hash | Set the overwrites |

> **Spec change (as of 2026)**: the docs now state that **updating** command
> permissions requires a Bearer token (the `applications.commands.permissions.update`
> scope). Calling `edit_application_command_permissions` with a bot token may
> error (fetching still works with a bot token). OAuth2 is out of scope for
> this library, so updates are not guaranteed.

- `edit_...` is a **full replacement**; existing overwrites disappear
- Each entry is `{ id, type, permission }`; `permission` is a boolean
- `type` is `role` (1) / `user` (2) / `channel` (3). Default `role`
- Commands with empty overwrites fall back to the command's default
  (`default_member_permissions`)

## Guild widget

```perl
my $settings = $client->get_guild_widget($guild_id);        # settings
my $widget   = $client->get_guild_widget_json($guild_id);   # body (no auth)

$client->update_guild_widget($guild_id,
    enabled    => 1,
    channel_id => $channel_id,
);

my $png = $client->get_guild_widget_image($guild_id, style => 'shield');
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_widget($guild_id)` | hash | Widget settings (authed, requires `MANAGE_GUILD`) |
| `get_guild_widget_json($guild_id)` | hash | Widget body (no auth) |
| `update_guild_widget($guild_id, %opts)` | hash | `enabled` / `channel_id` |
| `get_guild_widget_image($guild_id, %opts)` | string (PNG bytes) | Specify `style` |

`get_guild_widget_image` styles:

| Name | Value |
|---|---|
| `shield` | 1 |
| `banner1` | 2 |
| `banner2` | 3 |
| `banner3` | 4 |
| `banner4` | 5 |

- The PNG comes back as raw bytes; save it with `open my $fh, '>:raw', 'widget.png'`
- On failure `undef` + `last_error`

```perl
my $png = $client->get_guild_widget_image($guild_id, style => 'banner1');
if ($png) {
    open my $fh, '>:raw', 'widget.png' or die $!;
    print {$fh} $png;
    close $fh;
}
```

## Preview and vanity URL

```perl
my $preview = $client->get_guild_preview($guild_id);
print "$preview->{name}: about $preview->{approximate_member_count} members\n";

my $vanity = $client->get_guild_vanity_url($guild_id);
print "https://discord.gg/$vanity->{code}\n";
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_preview($guild_id)` | hash | A preview fetchable without joining |
| `get_guild_vanity_url($guild_id)` | hash | `{ code, uses }` (requires `MANAGE_GUILD`) |

## Disperl::Commands

Converts command permission target types between names and numbers.

```perl
use Disperl::Commands qw(
    command_permission_map command_permission_name command_permission_value
);

command_permission_value('channel');   # 3
command_permission_name(2);            # USER
```

| Name | Value |
|---|---|
| `ROLE` | 1 |
| `USER` | 2 |
| `CHANNEL` | 3 |

## Related pages

- [Client](client.md)
- [Interactions](interactions.md)
- [Entitlements / SKU](entitlements.md)
- [Role connections](role-connections.md)
- [OAuth2](oauth2.md)
- [Guilds / users / invites](guilds.md)
- [CLI](cli.md)
