# AutoMod

Creates, fetches, modifies, and deletes a guild's AutoMod rules (automatic
keyword / spam / mention / profile checks). Executions are recorded in the
[audit log](audit-log.md).

## Table of contents

- [List and fetch](#list-and-fetch)
- [Creation](#creation)
- [Triggers](#triggers)
- [Actions](#actions)
- [Modifying](#modifying)
- [Deletion](#deletion)
- [Type conversions](#type-conversions)
- [Keyword wildcards](#keyword-wildcards)
- [Permissions and notes](#permissions-and-notes)
- [CLI](#cli)
- [Related pages](#related-pages)

## List and fetch

```perl
my $rules = $client->get_guild_automod_rules($guild_id);
my $rule  = $client->get_guild_automod_rule($guild_id, $rule_id);
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_automod_rules($guild_id)` | array | Rule list |
| `get_guild_automod_rule($guild_id, $rule_id)` | hash | One rule |

Main rule fields:

| Field | Description |
|---|---|
| `id` / `guild_id` | Rule ID / guild ID |
| `name` | Rule name (1–100 chars) |
| `creator_id` | Creator |
| `event_type` | When it is evaluated ([events](#triggers)) |
| `trigger_type` | The kind of check ([triggers](#triggers)) |
| `trigger_metadata` | Conditions used for the check |
| `actions` | Actions on trigger |
| `enabled` | Whether enabled |
| `exempt_roles` / `exempt_channels` | Exempt roles / channels |

## Creation

```perl
my $rule = $client->create_guild_automod_rule(
    $guild_id,
    name         => 'anti-spam',
    event_type   => 'MESSAGE_SEND',      # defaults to MESSAGE_SEND
    trigger_type => 'KEYWORD',
    trigger_metadata => {
        keyword_filter => ['spam', 'crypto'],
        regex_patterns => ['https?://\\S+'],
        allow_list     => ['example.com'],
    },
    actions => [
        { type => 'BLOCK_MESSAGE',
          metadata => { custom_message => 'no ads' } },
        { type => 'SEND_ALERT_MESSAGE',
          metadata => { channel_id => $log_channel_id } },
    ],
    enabled         => 1,
    exempt_roles    => [$moderator_role_id],
    exempt_channels => [$staff_channel_id],
    reason          => 'anti-spam',
);
```

| Key | Required | Description |
|---|---|---|
| `name` | ✓ | 1–100 chars |
| `trigger_type` | ✓ | [Triggers](#triggers). A name or number |
| `actions` | ✓ | [Actions](#actions). 1–5 |
| `event_type` | | Defaults to `MESSAGE_SEND` |
| `trigger_metadata` | | Conditions per trigger |
| `enabled` | | API default when omitted (disabled) |
| `exempt_roles` | | Exempt roles (up to 20) |
| `exempt_channels` | | Exempt channels (up to 50) |
| `reason` | | Audit log reason (up to 512 chars) |

- Requires the `MANAGE_GUILD` permission
- Created rules stay disabled unless you pass `enabled => 1`
- Trigger types have caps like "1 rule per guild" (see [Permissions and notes](#permissions-and-notes))

## Triggers

`trigger_type` and `event_type` take names (variations allowed) or numbers.

### trigger_type

| Name | Value | Meaning | Cap per guild |
|---|---|---|---|
| `KEYWORD` | 1 | Contains registered keywords | 6 |
| `SPAM` | 3 | Common spam | 1 |
| `KEYWORD_PRESET` | 4 | Built-in word sets | 1 |
| `MENTION_SPAM` | 5 | Too many mentions | 1 |
| `MEMBER_PROFILE` | 6 | Profile contains keywords | 1 |

### event_type

| Name | Value | Meaning |
|---|---|---|
| `MESSAGE_SEND` | 1 | Message sent / edited |
| `MEMBER_UPDATE` | 2 | Profile edited |

### trigger_metadata

| Key | Triggers | Caps |
|---|---|---|
| `keyword_filter` | `KEYWORD` / `MEMBER_PROFILE` | 1,000 items, 60 chars each |
| `regex_patterns` | `KEYWORD` / `MEMBER_PROFILE` | 10 items, 260 chars each (Rust regex) |
| `allow_list` | `KEYWORD` / `MEMBER_PROFILE` | 100 items, 60 chars each |
| `allow_list` | `KEYWORD_PRESET` | 1,000 items, 60 chars each |
| `presets` | `KEYWORD_PRESET` | `PROFANITY` (1) / `SEXUAL_CONTENT` (2) / `SLURS` (3) |
| `mention_total_limit` | `MENTION_SPAM` | 0–50 |
| `mention_raid_protection_enabled` | `MENTION_SPAM` | Auto-detect mention raids |

- `KEYWORD` / `MEMBER_PROFILE` require `keyword_filter` or `regex_patterns`
- `KEYWORD_PRESET` requires `presets`
- `MENTION_SPAM` requires `mention_total_limit`
- Passing keys that do not fit the trigger `die`s locally

```perl
# keywords
$client->create_guild_automod_rule($guild_id,
    name => 'NG words', trigger_type => 'KEYWORD',
    trigger_metadata => { keyword_filter => ['ng', 'banned'] },
    actions => [ { type => 'BLOCK_MESSAGE' } ]);

# built-in word sets
$client->create_guild_automod_rule($guild_id,
    name => 'bad words', trigger_type => 'KEYWORD_PRESET',
    trigger_metadata => { presets => ['PROFANITY', 'SLURS'] },
    actions => [ { type => 'BLOCK_MESSAGE' } ]);

# mention limit
$client->create_guild_automod_rule($guild_id,
    name => 'mention limit', trigger_type => 'MENTION_SPAM',
    trigger_metadata => {
        mention_total_limit              => 5,
        mention_raid_protection_enabled => 1,
    },
    actions => [ { type => 'TIMEOUT', metadata => { duration_seconds => 600 } } ]);
```

## Actions

`actions` is an array of 1–5 items. Each has a `type` (name or number) and,
only when needed, `metadata`.

| Name | Value | metadata |
|---|---|---|
| `BLOCK_MESSAGE` | 1 | `custom_message` (up to 150 chars; `undef` clears) |
| `SEND_ALERT_MESSAGE` | 2 | `channel_id` (required) |
| `TIMEOUT` | 3 | `duration_seconds` (1–2,419,200) |
| `BLOCK_MEMBER_INTERACTION` | 4 | none |

- `TIMEOUT` is only available with `KEYWORD` / `MENTION_SPAM`
- `TIMEOUT` also requires the `MODERATE_MEMBERS` permission
- Unneeded `metadata` `die`s locally

```perl
actions => [
    { type => 'BLOCK_MESSAGE',
      metadata => { custom_message => 'that wording is not allowed' } },
    { type => 'SEND_ALERT_MESSAGE',
      metadata => { channel_id => $log_channel_id } },
    { type => 'TIMEOUT',
      metadata => { duration_seconds => 600 } },
]
```

## Modifying

```perl
# disable / enable
$client->update_guild_automod_rule($guild_id, $rule_id, enabled => 0);
$client->update_guild_automod_rule($guild_id, $rule_id, enabled => 1);

# change the name or conditions
$client->update_guild_automod_rule($guild_id, $rule_id,
    name => 'new name');
$client->update_guild_automod_rule($guild_id, $rule_id,
    trigger_type => 'KEYWORD',
    trigger_metadata => { keyword_filter => ['updated'] });

# replace the actions
$client->update_guild_automod_rule($guild_id, $rule_id,
    actions => [ { type => 'BLOCK_MESSAGE' } ]);
```

- Only the given fields are updated
- With no fields at all it `die`s (`no automod fields to update`)
- `actions` is a **replacement**

## Deletion

```perl
$client->delete_guild_automod_rule($guild_id, $rule_id, reason => 'unused');
```

- Returns `1` on success (204)
- **Deletion cannot be undone**

## Type conversions

`Disperl::AutoMod` converts between names and numbers.

```perl
use Disperl::AutoMod qw(
    automod_trigger_map automod_trigger_name automod_trigger_type
    automod_event_map   automod_event_name   automod_event_type
    automod_action_map  automod_action_name  automod_action_type
    automod_preset_map  automod_preset_name  automod_preset_type
);

my $name = automod_trigger_name(1);        # 'KEYWORD'
my $type = automod_trigger_type('mention-spam');  # 5
```

| Function | Description |
|---|---|
| `automod_trigger_map()` / `_name` / `_type` | Trigger types |
| `automod_event_map()` / `_name` / `_type` | Event types |
| `automod_action_map()` / `_name` / `_type` | Action types |
| `automod_preset_map()` / `_name` / `_type` | Built-in word sets |

Names absorb case and whitespace / hyphen / underscore differences.

## Keyword wildcards

`keyword_filter` / `allow_list` support `*` to change matching (case-insensitive).

| Form | Matches |
|---|---|
| `cat*` | starts with `cat` |
| `*cat` | ends with `cat` |
| `*cat*` | contains `cat` |
| `cat` | word match |

## Permissions and notes

| Operation | Permission |
|---|---|
| List / fetch / create / modify / delete | `MANAGE_GUILD` |
| `TIMEOUT` action | plus `MODERATE_MEMBERS` |

- The number of rules per guild is fixed per trigger type (`KEYWORD` 6, others 1)
- AutoMod can apply to bot messages and webhooks too
- Executions appear in the [audit log](audit-log.md) as `AUTO_MODERATION_*`

## CLI

```sh
perl test.pl automod                          # rule list
perl test.pl automod-rule <ID>                # details

# keyword rule (block + alert)
perl test.pl automod-create "anti-spam" --trigger KEYWORD \
    --keyword spam --keyword crypto --regex "https?://" \
    --allow example.com --block --custom-message "no ads" \
    --alert-channel <channel-id>

# mention limit (up to 5, then a 10-minute timeout)
perl test.pl automod-create "mention limit" --trigger MENTION_SPAM \
    --mention-limit 5 --timeout 600 --block

# built-in word sets
perl test.pl automod-create "bad words" --trigger KEYWORD_PRESET \
    --preset PROFANITY --preset SLURS --block-interaction

perl test.pl automod-edit <ID> --disable
perl test.pl automod-edit <ID> --enable
perl test.pl automod-edit <ID> --name "new name"
perl test.pl automod-delete <ID> --reason "unused"
```

| Option | Description |
|---|---|
| `--guild <ID>` | Target guild (defaults to the `.env` channel's guild) |
| `--trigger <type>` | Trigger type (required at creation) |
| `--event <type>` | Event type (default `MESSAGE_SEND`) |
| `--keyword` / `--regex` / `--preset` / `--allow` | `trigger_metadata` (repeatable) |
| `--mention-limit <N>` / `--raid-protection` | For `MENTION_SPAM` |
| `--block` / `--custom-message <text>` | Block the message |
| `--alert-channel <ID>` | Alert channel |
| `--timeout <seconds>` | Timeout |
| `--block-interaction` | Block interactions |
| `--exempt-role` / `--exempt-channel` | Exemptions (repeatable) |
| `--disabled` | Create disabled (enabled by default) |
| `--enable` / `--disable` | Enable / disable on edit |
| `--reason <reason>` | Audit log reason |

- The CLI's `automod-create` creates enabled (`enabled => 1`) by default
- Pass `--custom-message` together with `--block`
- Specifying `--block` etc. on `automod-edit` replaces `actions`

## Related pages

- [Audit log](audit-log.md)
- [Roles](roles.md)
- [Members](members.md)
- [Channel management](channels.md)
- [Limits](limits.md)
- [CLI](cli.md)
