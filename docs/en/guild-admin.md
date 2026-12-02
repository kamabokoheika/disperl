# Guild admin (screening, integrations, membership)

Helper APIs for bots managing guilds. For basic member / ban operations see
[Members](members.md).

## Table of contents

- [Member screening](#member-screening)
- [Integrations](#integrations)
- [Guild templates](#guild-templates)
- [Voice regions](#voice-regions)
- [Bulk bans](#bulk-bans)
- [The bot's guilds](#the-bots-guilds)
- [Disperl::Integration](#disperlintegration)
- [Related pages](#related-pages)

## Member screening

The screening form users agree to when joining (requires `MANAGE_GUILD`).

> **Spec change (as of 2026)**: the screening form fetch / edit endpoints were
> removed from the official docs (under a major overhaul). The implementation
> remains but behavior may change without notice.

```perl
my $form = $client->get_guild_member_verification($guild_id);

$client->update_guild_member_verification($guild_id,
    enabled     => 1,
    description => 'agree to the rules',
    form_fields => [
        { field_type => 'terms', label => 'rules', required => 1 },
        {
            field_type => 'multiple_choice_dropdown',
            label      => 'how did you find us',
            required   => 0,
            choices    => [ { label => 'friend', value => 'friend' } ],
        },
    ],
);
```

| Key | Description |
|---|---|
| `enabled` | Enable screening |
| `description` | Up to 300 chars |
| `form_fields` | Array of fields |

`form_fields`'s `field_type` is `terms` (0) / `text_input` (1) /
`multiple_choice_dropdown` (2). `label` is up to 45 chars. `choices` (only for
`multiple_choice_dropdown`) is an array of `{ label, value }`.

## Integrations

Twitch / YouTube and other guild integrations (requires `MANAGE_GUILD`).

```perl
my $integrations = $client->get_guild_integrations($guild_id);

$client->update_guild_integration($guild_id, $integration_id,
    expire_behavior     => 'kick',      # remove_role / kick
    expire_grace_period => 7,           # 0–30 days
    enable_emoticons    => 1,
);

$client->delete_guild_integration($guild_id, $integration_id, reason => 'revoked');
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_integrations($guild_id)` | array | Integration list |
| `update_guild_integration($guild_id, $id, %opts)` | hash | `expire_behavior` / `expire_grace_period` / `enable_emoticons` |
| `delete_guild_integration($guild_id, $id, %opts)` | `1` | `reason` |

- Only some integration types are editable

## Guild templates

Save and share a guild's structure as a template (requires `MANAGE_GUILD`).

```perl
my $templates = $client->get_guild_templates($guild_id);

my $template = $client->create_guild_template($guild_id,
    name        => 'template',
    description => 'description',
);

my $public = $client->get_guild_template($template->{code});   # no auth

$client->sync_guild_template($guild_id, $template->{code});     # sync to the current state
$client->update_guild_template($guild_id, $template->{code}, name => 'renamed');
$client->delete_guild_template($guild_id, $template->{code});
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_templates($guild_id)` | array | Template list |
| `get_guild_template($code)` | hash | Fetch by code (**no auth**) |
| `create_guild_template($guild_id, %opts)` | hash | `name` / `description` |
| `sync_guild_template($guild_id, $code)` | hash | Sync to the current guild state |
| `update_guild_template($guild_id, $code, %opts)` | hash | `name` / `description` |
| `delete_guild_template($guild_id, $code)` | `1` | Delete |

- `name` is 1–100 chars; `description` up to 120
- **Creating a guild** from a template is a user-account operation (not for bots)
- The public fetch path as of 2026 is `GET /guilds/templates/{code}`
  (this implementation uses that)

## Voice regions

```perl
my $regions      = $client->get_guild_voice_regions($guild_id);   # available for the guild
my $all_regions  = $client->get_voice_regions;                    # global
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_voice_regions($guild_id)` | array | Regions available for the guild |
| `get_voice_regions()` | array | The global region list |

## Bulk bans

Ban multiple users at once (requires `BAN_MEMBERS`; up to 200).

```perl
my $result = $client->bulk_ban_guild_members($guild_id, [ $id1, $id2 ],
    delete_message_seconds => 86400,    # also delete recent messages
    reason                 => 'raid',
);

for my $id (@{ $result->{banned_users} || [] }) { print "banned: $id\n" }
for my $id (@{ $result->{failed_users} || [] }) { print "failed: $id\n" }
```

| Method | Returns | Description |
|---|---|---|
| `bulk_ban_guild_members($guild_id, $user_ids, %opts)` | hash | `{ banned_users, failed_users }` |

- `user_ids` is 1–200
- Yourself and already-banned users go into `failed_users`

## The bot's guilds

```perl
# guilds the bot joined
my $guilds = $client->get_current_user_guilds(limit => 200, with_counts => 1);

# your member info in a guild
my $member = $client->get_current_user_guild_member($guild_id);

# leave a guild (owners cannot)
$client->leave_guild($guild_id);
```

| Method | Returns | Description |
|---|---|---|
| `get_current_user_guilds(%opts)` | array | `before` / `after` / `limit` (1–200) / `with_counts` / `shard` |
| `get_current_user_guild_member($guild_id)` | hash | Your member info (※) |
| `leave_guild($guild_id)` | `1` | Leave |

- With Large Bot Sharding, fetch per shard with
  `get_current_user_guilds(shard => $n)` (`$n` up to `max_concurrency - 1`)
- ※ `get_current_user_guild_member` officially requires
  **`guilds.members.read` (OAuth2)** per the docs; it may not work with a bot token

## Disperl::Integration

Converts integration types between names and numbers.

```perl
use Disperl::Integration qw(
    integration_type_map integration_type_name integration_type_value
    integration_expire_behavior_map integration_expire_behavior_name
    integration_expire_behavior_value
);

integration_type_value('youtube');              # 2
integration_expire_behavior_value('kick');      # 1
```

| Integration type | Value | Expire behavior | Value |
|---|---|---|---|
| `TWITCH` | 1 | `REMOVE_ROLE` | 0 |
| `YOUTUBE` | 2 | `KICK` | 1 |
| `DISCORD` | 3 | | |
| `GUILD_SUBSCRIPTION` | 4 | | |

## Related pages

- [Members](members.md)
- [Guild settings](guild-settings.md)
- [Guilds / users / invites](guilds.md)
- [Audit log](audit-log.md)
- [CLI](cli.md)
