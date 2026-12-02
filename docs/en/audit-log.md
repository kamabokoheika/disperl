# Audit log

Fetches a guild's audit log (who did what). For the side that attaches audit
log reasons (`X-Audit-Log-Reason`), see [Roles](roles.md) / [Members](members.md) /
[Channel management](channels.md).

## Table of contents

- [Fetching](#fetching)
- [Response](#response)
- [Event types](#event-types)
- [Changes](#changes)
- [options](#options)
- [Paging](#paging)
- [Converting event names](#converting-event-names)
- [CLI](#cli)
- [Notes](#notes)
- [Related pages](#related-pages)

## Fetching

```perl
my $log = $client->get_guild_audit_log(
    $guild_id,
    user_id     => $user_id,          # filter by the executor
    action_type => 'MEMBER_KICK',     # filter by type (numbers work too)
    before      => $entry_id,         # older than this ID
    after       => $entry_id,         # newer than this ID
    limit       => 50,                # 1–100 (default 50)
);
```

| Key | Description |
|---|---|
| `user_id` | Filter by the executor (user ID) |
| `action_type` | Event type: a name or number ([Event types](#event-types)) |
| `before` | Older than this audit log entry ID |
| `after` | Newer than this audit log entry ID |
| `limit` | 1–100; Discord's default (50) when omitted |

- Requires the `VIEW_AUDIT_LOG` permission
- The result is an **audit_log object** (hash); on failure `undef` + `last_error`
- Using `before` / `after` exclusively is the easiest pattern ([Paging](#paging))

## Response

```perl
$log = {
    audit_log_entries     => [ ... ],  # entries (newest first)
    users                 => [ ... ],  # users appearing in the entries
    webhooks              => [ ... ],
    integrations          => [ ... ],
    threads               => [ ... ],
    application_commands  => [ ... ],
    auto_moderation_rules => [ ... ],
    guild_scheduled_events=> [ ... ],
};
```

Main entry fields:

| Field | Description |
|---|---|
| `id` | Entry ID (also usable to derive the time) |
| `action_type` | Event type (number) |
| `target_id` | The target's ID (user / role / channel etc.) |
| `user_id` | The executor's ID; look up the name in `users` |
| `reason` | Audit log reason (if attached) |
| `changes` | Array of changes ([changes](#changes)) |
| `options` | Event-specific extra info ([options](#options)) |

```perl
my %users = map { $_->{id} => $_ } @{ $log->{users} || [] };

for my $entry (@{ $log->{audit_log_entries} || [] }) {
    my $user = $users{ $entry->{user_id} // '' } || {};
    printf "%s by %s (target: %s)\n",
        $entry->{action_type},
        $user->{global_name} // $user->{username} // $entry->{user_id} // '?',
        $entry->{target_id} // '-';
}
```

## Event types

Notable ones:

| Name | Value | Meaning |
|---|---|---|
| `GUILD_UPDATE` | 1 | Server settings changed |
| `CHANNEL_CREATE` / `UPDATE` / `DELETE` | 10 / 11 / 12 | Channel created / changed / deleted |
| `CHANNEL_OVERWRITE_CREATE` / `UPDATE` / `DELETE` | 13 / 14 / 15 | Permission overwrite changes |
| `CHANNEL_POSITION_UPDATE` | 16 | Channel reordered |
| `MEMBER_KICK` | 20 | Kick |
| `MEMBER_PRUNE` | 21 | Prune |
| `MEMBER_BAN_ADD` / `REMOVE` | 22 / 23 | Ban / unban |
| `MEMBER_UPDATE` | 24 | Nickname etc. changed |
| `MEMBER_ROLE_UPDATE` | 25 | Role granted / revoked |
| `MEMBER_MOVE` / `DISCONNECT` | 26 / 27 | Voice moved / disconnected |
| `ROLE_CREATE` / `UPDATE` / `DELETE` | 30 / 31 / 32 | Role created / changed / deleted |
| `ROLE_POSITION_UPDATE` | 33 | Roles reordered |
| `INVITE_CREATE` / `UPDATE` / `DELETE` | 40 / 41 / 42 | Invites |
| `WEBHOOK_CREATE` / `UPDATE` / `DELETE` | 50 / 51 / 52 | Webhooks |
| `MESSAGE_DELETE` / `BULK_DELETE` / `PIN` / `UNPIN` | 72 / 73 / 74 / 75 | Message operations |
| `GUILD_SCHEDULED_EVENT_*` | 100–102 | Scheduled events |
| `THREAD_CREATE` / `UPDATE` / `DELETE` | 110 / 111 / 112 | Threads |
| `AUTO_MODERATION_RULE_*` | 140–142 | AutoMod rules |
| `AUTO_MODERATION_*` | 143–146 | AutoMod executions |

All 71 kinds can be printed with `perl test.pl audit-log --actions`; from code
use `audit_action_map()`.

## Changes

`changes` is an array of "which field changed how".

```perl
for my $change (@{ $entry->{changes} || [] }) {
    printf "%s: %s -> %s\n",
        $change->{key},
        defined $change->{old_value} ? $change->{old_value} : '(none)',
        defined $change->{new_value} ? $change->{new_value} : '(none)';
}
```

| Field | Description |
|---|---|
| `key` | The changed field name |
| `old_value` | Before. When absent, "was previously null" |
| `new_value` | After. When absent, "was reset / became null" |

- Values are not always strings (arrays, objects, numbers, etc.)
- In `MEMBER_ROLE_UPDATE`, `key` is `$add` / `$remove` and `new_value` holds an
  array of `{ id, name }`
- In `APPLICATION_COMMAND_PERMISSION_UPDATE`, `key` is a role / channel / user ID

## options

Some events carry extra info in `options`.

| Field | Content |
|---|---|
| `channel_id` | Target channel |
| `message_id` | Target message |
| `count` | Target count / number of position changes |
| `id` | The overwrite's target ID |
| `type` | The overwrite's type (`"0"` role / `"1"` member) |
| `role_name` | The overwrite's role name |
| `delete_member_days` / `members_removed` | Prune days / people |
| `integration_type` | The integration acting as the executor |
| `auto_moderation_rule_name` / `auto_moderation_rule_trigger_type` | AutoMod info |
| `status` | The voice channel's status |

## Paging

- With `before`: **newest first** (descending IDs)
- With `after`: **oldest first** (ascending IDs)
- Without either: from the newest
- `after => 0` fetches from the oldest

```perl
# latest 50 → 50 more older ones
my $page1 = $client->get_guild_audit_log($guild_id, limit => 50);
my $last  = $page1->{audit_log_entries}[-1]{id};
my $page2 = $client->get_guild_audit_log($guild_id,
    before => $last, limit => 50);
```

## Converting event names

`Disperl::AuditLog` converts between names and numbers.

```perl
use Disperl::AuditLog qw(
    audit_action_map audit_action_name audit_action_type
);

my $map  = audit_action_map();          # { MEMBER_KICK => 20, ... }
my $name = audit_action_name(20);       # 'MEMBER_KICK'
my $type = audit_action_type('member-kick');  # 20 (numbers also fine)
```

| Function | Description |
|---|---|
| `audit_action_map()` | The full name => value map |
| `audit_action_name($value)` | Name from a value; `undef` if unknown |
| `audit_action_type($name)` | Value from a name (variations allowed) or a number; unknown ones `die` |

## CLI

```sh
perl test.pl audit-log                         # latest 50
perl test.pl audit-log --limit 20
perl test.pl audit-log --action MEMBER_KICK    # kicks only
perl test.pl audit-log --action 25             # numbers work too
perl test.pl audit-log --user <user-id>
perl test.pl audit-log --before <entry-id>
perl test.pl audit-log --after 0               # from the oldest
perl test.pl audit-log --actions               # list the event types
```

| Option | Description |
|---|---|
| `--guild <ID>` | Target guild (defaults to the `.env` channel's guild) |
| `--user <ID>` | Filter by the executor |
| `--action <type>` | Event type (name / number) |
| `--before <ID>` / `--after <ID>` | Paging |
| `--limit <N>` | 1–100 |
| `--actions` | Print the event types (no API call) |

## Notes

- **Requires the `VIEW_AUDIT_LOG` permission**; otherwise `403 Missing Permissions`
- Audit log retention depends on Discord's side (not unlimited)
- `reason` is recorded only when `reason => '...'` was attached to the operation
- The audit log includes the bot's own actions too
- Entry `id`s are snowflakes, so a `_snowflake_time`-style calculation converts them to timestamps

## Related pages

- [AutoMod](automod.md)
- [Roles](roles.md)
- [Members](members.md)
- [Channel management](channels.md)
- [Guilds / users / invites](guilds.md)
- [Limits](limits.md)
- [CLI](cli.md)
