# Guild settings / welcome screen / onboarding

Guild-wide settings, the welcome screen, and onboarding. All of them require
the `MANAGE_GUILD` permission (some are owner-only).

## Table of contents

- [Changing guild settings](#changing-guild-settings)
- [Incident actions](#incident-actions)
- [Welcome screen](#welcome-screen)
- [Onboarding](#onboarding)
- [Disperl::Guild](#disperlguild)
- [Related pages](#related-pages)

## Changing guild settings

```perl
my $guild = $client->update_guild($guild_id,
    name                          => 'new name',
    verification_level            => 'high',
    default_message_notifications => 'only_mentions',
    explicit_content_filter       => 'all_members',
    afk_channel_id                => $afk_channel_id,
    afk_timeout                   => 300,
    system_channel_id             => $system_channel_id,
    system_channel_flags          => ['suppress_join_notifications'],
    icon                          => 'icon.png',
    reason                        => 'settings change',
);
```

| Key | Description |
|---|---|
| `name` | 2–100 chars |
| `description` | Up to 300 chars |
| `verification_level` | `none` / `low` / `medium` / `high` / `very_high` |
| `default_message_notifications` | `all_messages` / `only_mentions` |
| `explicit_content_filter` | `disabled` / `members_without_roles` / `all_members` |
| `afk_channel_id` | AFK channel; `undef` clears |
| `afk_timeout` | 60 / 300 / 900 / 1800 / 3600 seconds |
| `system_channel_id` / `rules_channel_id` / `public_updates_channel_id` / `safety_alerts_channel_id` | Each channel; `undef` clears |
| `system_channel_flags` | Integer, or an array of flag names (below) |
| `premium_progress_bar_enabled` | Boolean |
| `icon` / `splash` / `discovery_splash` / `banner` | File path / data URI; `undef` clears |
| `features` | Array of strings |
| `preferred_locale` | Locale string |
| `reason` | Audit log reason |

`system_channel_flags` flag names:

| Name | Bit | Meaning |
|---|---|---|
| `suppress_join_notifications` | 1<<0 | Suppress join notifications |
| `suppress_premium_subscriptions` | 1<<1 | Suppress boost notifications |
| `suppress_guild_reminder_notifications` (formerly `suppress_guild_reminder`) | 1<<2 | Suppress setup tips |
| `suppress_join_notification_replies` | 1<<3 | Suppress replies to join notifications |
| `suppress_role_subscription_purchase_notifications` (formerly `suppress_role_update_notifications`) | 1<<4 | Suppress role subscription purchase notifications |
| `suppress_role_subscription_purchase_notification_replies` | 1<<5 | Suppress replies to role subscription notifications |

- With no fields at all it `die`s (`no guild fields to update`)
- `icon` etc. build a data URI from a file path automatically

## Incident actions

As anti-raid measures you can temporarily disable invites and DMs (requires
`MANAGE_GUILD`, up to 24 hours).

```perl
my $incidents = $client->update_guild_incident_actions($guild_id,
    invites_disabled_until => '2026-12-01T20:00:00Z',
    dms_disabled_until     => '2026-12-01T18:00:00Z',
);

# lift them
$client->update_guild_incident_actions($guild_id,
    invites_disabled_until => undef,
    dms_disabled_until     => undef,
);
```

| Key | Description |
|---|---|
| `invites_disabled_until` | When to re-enable invites; `undef` clears |
| `dms_disabled_until` | When to re-enable DMs; `undef` clears |

- The result is incidents data (`invites_disabled_until` / `dms_disabled_until` /
  `raid_detected_at` etc.)
- You can specify up to 24 hours from now

## Welcome screen

```perl
my $screen = $client->get_guild_welcome_screen($guild_id);

$client->update_guild_welcome_screen($guild_id,
    enabled     => 1,
    description => 'welcome',
    welcome_channels => [
        {
            channel_id  => $rules_channel_id,
            description => 'read the rules first',
            emoji_name  => "\x{1F44B}",
        },
    ],
);
```

| Key | Description |
|---|---|
| `enabled` | Boolean |
| `description` | Up to 140 chars |
| `welcome_channels` | Array of `{ channel_id, description?, emoji_id?, emoji_name? }` |

- `channel_id` is required; `description` is up to 100 chars
- Exactly one of `emoji_id` / `emoji_name`

## Onboarding

```perl
my $onboarding = $client->get_guild_onboarding($guild_id);

$client->update_guild_onboarding($guild_id,
    enabled             => 1,
    mode                => 'onboarding_advanced',
    default_channel_ids => [ $general_channel_id ],
    prompts             => [
        {
            type          => 'multiple_choice',
            title         => 'What brings you here?',
            single_select => 0,
            required      => 1,
            in_onboarding => 1,
            options       => [
                {
                    title       => 'Chat',
                    description => 'hang out',
                    channel_ids => [ $general_channel_id ],
                    emoji_name  => "\x{1F4AC}",
                },
            ],
        },
    ],
);
```

| Key | Description |
|---|---|
| `enabled` | Boolean |
| `mode` | `onboarding_default` (0) / `onboarding_advanced` (1) |
| `default_channel_ids` | Channel IDs visible right after joining |
| `prompts` | Array of prompts |

Prompt `type` is `multiple_choice` (0) / `dropdown` (1).

> By Discord's design this is a **full replacement via PUT**. Existing settings
> disappear. Fetch the current settings, change only what you need, and send
> it back.

## Disperl::Guild

Converts guild setting types between names and numbers.

```perl
use Disperl::Guild qw(
    guild_verification_map guild_verification_name guild_verification_value
    guild_notification_value guild_content_filter_value
    guild_afk_timeout_value guild_system_channel_flags
    guild_onboarding_mode_value guild_onboarding_prompt_value
);

guild_verification_value('very_high');            # 4
guild_system_channel_flags([ 'suppress_join_notifications' ]);  # 1
guild_afk_timeout_value(300);                     # 300
```

Names absorb case and whitespace / hyphen / underscore differences.

## Related pages

- [Guilds / users / invites](guilds.md)
- [Channel management](channels.md)
- [Roles](roles.md)
- [Limits](limits.md)
- [CLI](cli.md)
