# Limits

The limits that disperl **validates before sending**. Exceeding anything listed
here `die`s (it never becomes an API error).

> Discord-side limits (file size, rate limits, etc.) are separate. When the API
> rejects something you get `undef` + `last_error`.

## Messages

| Item | Limit | Methods |
|---|---|---|
| Body | 2,000 chars | shared by `send_message` / `edit_message` etc. |
| Number of embeds | 10 | shared |
| `title` | 256 chars | shared |
| `description` | 4,096 chars | shared |
| Number of `fields` | 25 | shared |
| `fields[].name` | 256 chars | shared |
| `fields[].value` | 1,024 chars | shared |
| `footer.text` | 2,048 chars | shared |
| `author.name` | 256 chars | shared |
| Total characters across embeds | 6,000 chars | shared |
| Sticker count | 3 | `send_message` etc. (`sticker_ids`) |
| `nonce` | 25 chars | shared |
| `allowed_mentions.parse` | `users` / `roles` / `everyone` | shared |
| Pagination `limit` | per method (25 / 50 / 100 / 1000) | `each_*` |
| Attachment count | 10 | `send_file*` / `execute_webhook` / `create_followup_message` |
| Bulk delete count | 2–100 | `bulk_delete_messages` |
| History `limit` | 1–100 | `get_messages` |
| Pin list `limit` | 1–50 | `get_channel_pins` |
| Search `limit` / `offset` | 1–25 / 0–9975 | `search_guild_messages` |
| Search `content` | 1,024 chars | `search_guild_messages` |
| Search arrays (`channel_id` etc.) | 100–500 max | `search_guild_messages` |

## Polls

| Item | Limit |
|---|---|
| Question | 300 chars |
| Number of answers | 2–10 |
| Each answer | 55 chars |
| `duration` | 1–768 hours |
| Voter `limit` | 1–100 (default 25) |

## Threads

| Item | Limit |
|---|---|
| `name` on edit | 1–100 chars |
| `auto_archive_duration` | 60 / 1440 / 4320 / 10080 |
| `rate_limit_per_user` | 0–21,600 |
| List `limit` | 1–100 |
| Member list `limit` | 1–100 |

## Forums / media

| Item | Limit | Methods |
|---|---|---|
| Post `name` | 1–100 chars | `create_forum_post` |
| Body | 2,000 chars | `create_forum_post` |
| `applied_tags` | 5 | `create_forum_post` |
| Attachment count | 10 | `create_forum_post` |
| `auto_archive_duration` | 60 / 1440 / 4320 / 10080 | `create_forum_post` |
| `rate_limit_per_user` | 0–21,600 | `create_forum_post` |
| `available_tags` | 20, tag names up to 20 chars | `update_channel` |
| `default_forum_layout` / `default_sort_order` | known names or numbers | `update_channel` |

## Emojis / stickers / soundboard

| Item | Limit | Methods |
|---|---|---|
| Emoji `name` | 2–32 chars | `create_guild_emoji` / `update_guild_emoji` |
| Sticker `name` | 2–30 chars | `create_guild_sticker` / `update_guild_sticker` |
| Sound `name` | 1–32 chars | `create_guild_soundboard_sound` etc. |
| Sound `volume` | 0–1 | same |

## Stage instances

| Item | Limit | Methods |
|---|---|---|
| `topic` | 1–120 chars | `create_stage_instance` / `update_stage_instance` |
| `privacy_level` | `public` (1) / `guild_only` (2) | same |

## App info / command permissions

| Item | Limit | Methods |
|---|---|---|
| Permission entry `type` | `role` (1) / `user` (2) / `channel` (3) | `edit_application_command_permissions` |
| Widget `style` | 1–5 (`shield` / `banner1`–`banner4`) | `get_guild_widget_image` |
| App emoji `name` | 2–32 chars | `create_application_emoji` etc. |

## Application commands

| Item | Limit | Target |
|---|---|---|
| Command name | 1–32 chars (`CHAT_INPUT` lowercase, only `-` / `_` / letters / digits) | `command` |
| Option name | 1–32 chars, lowercase, only `-` / `_` / letters / digits | `option` |
| Description | 1–100 chars (not needed for `USER` / `MESSAGE`) | same |
| Top-level options | 25 | `command` |
| Subcommand children | 25, `SUB_COMMAND` only (groups) | `option` |
| choices | 25, only `STRING` / `INTEGER` / `NUMBER` | `option` |
| String choice | 1–100 chars | `option` |
| `min_value` / `max_value` | ±2^53 (`INTEGER` must be integral) | `option` |
| `channel_types` | values 0–16 | `option` |
| `integration_types` | 0–1 | `command` |
| `contexts` | 0–2 | `command` |
| Name / description localizations | 32 / 100 chars (choice names 100) | `command` / `option` |

## Guild settings / welcome / onboarding

| Item | Limit | Methods |
|---|---|---|
| Guild `name` | 2–100 chars | `update_guild` |
| Guild `description` | 300 chars | `update_guild` |
| `afk_timeout` | 60 / 300 / 900 / 1800 / 3600 | `update_guild` |
| Welcome `description` | 140 chars (channels 100 chars) | `update_guild_welcome_screen` |
| Onboarding `mode` | `onboarding_default` (0) / `onboarding_advanced` (1) | `update_guild_onboarding` |

## Entitlements / role connections

| Item | Limit | Methods |
|---|---|---|
| Entitlement list `limit` | 1–100 | `get_entitlements` / `get_sku_subscriptions` |
| Test entitlement `owner_type` | `guild_subscription` (1) / `user_subscription` (2) | `create_test_entitlement` |
| Role connection metadata | max 5 | `update_application_role_connection_metadata` |
| Role connection `key` | 1–50 chars of `[a-z0-9_]` | same |
| Role connection `name` / `description` | 100 / 200 chars | same |

## Guild admin (screening / integrations / membership)

| Item | Limit | Methods |
|---|---|---|
| Bulk ban `user_ids` | 1–200 | `bulk_ban_guild_members` |
| `delete_message_seconds` | 0–604,800 | `bulk_ban_guild_members` |
| Voice status | 1–500 chars | `set_channel_voice_status` |
| Screening `description` | 300 chars | `update_guild_member_verification` |
| Screening `label` | 45 chars | same |
| Incident suspension | up to 24 hours ahead | `update_guild_incident_actions` |
| Integration `expire_grace_period` | 0–30 days | `update_guild_integration` |
| Own guilds `limit` | 1–200 | `get_current_user_guilds` |
| Template `name` / `description` | 1–100 / 120 chars | `create_guild_template` etc. |
| App `description` | 400 chars | `update_current_application` |
| Invite `target_user_ids` / bulk `user_ids` | max 1000 | `create_invite` / `bulk_*_invite_target_users` |
| `get_current_user_guilds` `limit` | 1–200 | `get_current_user_guilds` |
| App `tags` | max 5 | `update_current_application` |
| `event_webhooks_status` | 1 (disabled) / 2 (enabled) | `update_current_application` |
| Role connection `platform_name` / `platform_username` | 50 / 100 chars | `update_user_role_connection` |
| Group DM | max 10 (Discord side) | `create_group_dm` |

## Channels

| Item | Limit |
|---|---|
| `name` | 1–100 chars |
| `topic` | 4,096 chars (text channels are 1,024 on Discord's side) |
| `rate_limit_per_user` | 0–21,600 |
| `bitrate` | 8,000+ |
| `user_limit` | 0–10,000 |
| `default_auto_archive_duration` | 60 / 1440 / 4320 / 10080 |
| `available_tags` | up to 20, tag names up to 20 chars |
| Permission overwrite `type` | `0` (role) / `1` (member) |
| Reorder `position` | 0+ |

## Roles

| Item | Limit |
|---|---|
| `name` | 1–100 chars (required at creation) |
| `color` / `colors` values | 0–16,777,215 |
| `unicode_emoji` | string |
| `icon` | `data:image/...;base64,...` only |
| `reason` (audit log) | 512 chars |
| Reorder array | not empty, `position` 0+ |
| `reason` (audit log) | 512 chars |

## Members

| Item | Limit |
|---|---|
| `nick` | 32 chars |
| List / search / ban list `limit` | 1–1,000 |
| `delete_message_seconds` (ban) | 0–604,800 |
| Prune `days` | 1–30 (default 7) |
| `communication_disabled_until` | ISO8601 (e.g. `2026-12-01T20:00:00Z`) |
| `reason` (audit log) | 512 chars |

## Audit log

| Item | Limit |
|---|---|
| Fetch `limit` | 1–100 (default 50) |
| `action_type` | known event name or number |
| `user_id` / `before` / `after` | non-empty strings |

## AutoMod

| Item | Limit |
|---|---|
| `name` | 1–100 chars |
| `actions` | 1–5 |
| `keyword_filter` | 1,000 items, 60 chars each |
| `regex_patterns` | 10 items, 260 chars each |
| `allow_list` | 100 items (`KEYWORD_PRESET` 1,000), 60 chars each |
| `mention_total_limit` | 0–50 |
| `custom_message` (BLOCK_MESSAGE) | 150 chars |
| `duration_seconds` (TIMEOUT) | 1–2,419,200 |
| `exempt_roles` | 20 |
| `exempt_channels` | 50 |
| `reason` (audit log) | 512 chars |

## Scheduled events

| Item | Limit |
|---|---|
| `name` | 1–100 chars |
| `description` | 1–1,000 chars |
| `location` | 1–100 chars |
| Attendee list `limit` | 1–100 (default 100) |
| `SCHEDULED` / `ACTIVE` events | 100 per guild (Discord side) |

## Webhook

| Item | Limit |
|---|---|
| `name` | 80 chars |
| `reason` (audit log) | 512 chars |
| Attachment count | 10 |

## Interactions

| Item | Limit |
|---|---|
| Autocomplete choices | 25 |
| Choice `name` / `value` | 100 chars each |
| Time to respond | 3 seconds (a Discord-side limit) |

## Components

| Item | Limit |
|---|---|
| Action Row items | 1–5 |
| `text_input` `min_length` / `max_length` | 0–4,000 (`min <= max`) |
| `label` | 45 chars; `description` 100 chars |
| `text_display` `content` | 4,000 chars |
| `thumbnail` / media `description` | 1,024 chars |
| `media_gallery` `items` | 1–10 |
| `section` `components` | 1–3 |
| `file_upload` `min_values` / `max_values` / `file_types` | 0–10 / 1–10 / max 10 |
| `string_select` `options` | 1–25 |
| `radio_group` `options` | 2–10 |
| `checkbox_group` `options` | 1–10 |
| Option `value` / `label` / `description` | 100 chars each |
| Select `min_values` / `max_values` | 0–25 (`min <= max`) |
| `channel_types` | 0–16 |
| Container `accent_color` | 0–16,777,215 |

## Discord-side limits (no local validation)

disperl does not validate these and passes them to the API as-is. Exceeding
them becomes an API error (`undef` + `last_error`).

| Item | Guide |
|---|---|
| Reaction list `limit` | 100 |
| Single attachment size | depends on the server's settings |
| Rate limits | per bucket; retried automatically |
| Channels per guild | 500 (Discord side) |
| Channels per category | 50 (Discord side) |
| AutoMod KEYWORD rules | 6 per guild (Discord side) |
| Non-KEYWORD AutoMod rules | 1 per kind per guild (Discord side) |

## Validation kinds

| Kind | Example | Behavior |
|---|---|---|
| Local validation | 2,001-char body, 11 embeds | `die` (exception) |
| API error | missing permissions, missing ID | `undef` + `last_error` |
| API-side limits | oversized files, rate limits | `undef` + `last_error` (429 retries automatically) |

## Related pages

- [Messages](messages.md)
- [Threads](threads.md)
- [Forums / media](forums.md)
- [Channels](channels.md)
- [Emojis / stickers / soundboard](emojis-stickers.md)
- [Stage instances](stage.md)
- [Applications](applications.md)
- [Guild settings](guild-settings.md)
- [Guild admin](guild-admin.md)
- [Entitlements / SKU](entitlements.md)
- [Role connections](role-connections.md)
- [OAuth2](oauth2.md)
- [Roles](roles.md)
- [Members](members.md)
- [Audit log](audit-log.md)
- [AutoMod](automod.md)
- [Scheduled events](events.md)
- [Webhooks](webhooks.md)
- [Interactions](interactions.md)
- [Command builders](commands.md)
- [Router](router.md)
- [Components](components.md)
