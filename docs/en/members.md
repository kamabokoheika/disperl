# Member management

Fetching, searching, and modifying guild members; granting / revoking roles;
kick, ban, prune; and computing effective permissions. For creating and
editing roles themselves see [Roles](roles.md).

## Table of contents

- [Listing, fetching, searching](#listing-fetching-searching)
- [Modifying a member](#modifying-a-member)
- [Granting / revoking roles](#granting--revoking-roles)
- [Kick](#kick)
- [Ban, unban, list](#ban-unban-list)
- [Prune](#prune)
- [Effective permissions](#effective-permissions)
- [Required intents and permissions](#required-intents-and-permissions)
- [Related pages](#related-pages)

## Listing, fetching, searching

```perl
my $members = $client->get_guild_members($guild_id, limit => 100, after => $user_id);
my $member  = $client->get_guild_member($guild_id, $user_id);
my $found   = $client->search_guild_members($guild_id, 'kama', limit => 10);
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_members($guild_id, %opts)` | array | Member list. `limit` 1–1,000; page with `after` |
| `get_guild_member($guild_id, $user_id)` | hash | One member |
| `search_guild_members($guild_id, $query, %opts)` | array | Search by username / nickname. `limit` 1–1,000 |

```perl
# paging (pass the previous page's last user ID to after)
my $page1 = $client->get_guild_members($guild_id, limit => 1000);
my $last  = $page1->[-1]{user}{id};
my $page2 = $client->get_guild_members($guild_id, limit => 1000, after => $last);
```

Main member fields:

| Field | Description |
|---|---|
| `user` | `id` / `username` / `global_name` / `bot` etc. |
| `nick` | Server nickname (`null` when unset) |
| `roles` | Array of role IDs |
| `joined_at` | Join date (ISO8601) |
| `communication_disabled_until` | Timeout end (ISO8601; `null` when none) |
| `mute` / `deaf` | Voice mute / speaker mute |
| `flags` | Member flags |

## Modifying a member

```perl
# nickname
$client->modify_guild_member($guild_id, $user_id, nick => 'new name');
$client->modify_guild_member($guild_id, $user_id, nick => undef);   # restore

# replace the roles entirely
$client->modify_guild_member($guild_id, $user_id, roles => [$role_id]);
$client->modify_guild_member($guild_id, $user_id, roles => []);      # remove all roles

# voice state
$client->modify_guild_member($guild_id, $user_id, mute => 1, deaf => 1);
$client->modify_guild_member($guild_id, $user_id, channel_id => $voice_channel_id);
$client->modify_guild_member($guild_id, $user_id, channel_id => undef);  # disconnect

# timeout (ISO8601; undef clears it)
$client->modify_guild_member($guild_id, $user_id,
    communication_disabled_until => '2026-12-01T20:00:00Z');
$client->modify_guild_member($guild_id, $user_id,
    communication_disabled_until => undef);
```

| Key | Description |
|---|---|
| `nick` | 1–32 chars, or `undef` to remove |
| `roles` | Array of role IDs; duplicates removed. `[]` clears all |
| `mute` / `deaf` | Booleans |
| `channel_id` | Voice channel to move to, or `undef` to disconnect |
| `communication_disabled_until` | ISO8601 (`2026-12-01T20:00:00Z` etc.), or `undef` |
| `flags` | Integer |
| `reason` | Audit log reason |

- With no fields at all it `die`s (`no member fields to update`)
- `roles` is a **replacement**. For add / remove only, use the dedicated
  methods below
- Timeouts require `MODERATE_MEMBERS`

Your own nickname can be changed with `modify_current_member`
(`CHANGE_NICKNAME`).

```perl
$client->modify_current_member($guild_id, nick => 'me');
$client->modify_current_member($guild_id, nick => undef);   # restore
```

## Granting / revoking roles

```perl
$client->add_guild_member_role($guild_id, $user_id, $role_id);
$client->remove_guild_member_role($guild_id, $user_id, $role_id);
```

- Returns `1` on success (204)
- Requires `MANAGE_ROLES`
- Roles above the bot's highest role cannot be touched
- `@everyone` cannot be granted or revoked

## Adding members via OAuth2

You can add a user holding a `guilds.join` access token to a guild
(the bot must already be in that guild).

```perl
my $member = $client->add_guild_member($guild_id, $user_id,
    access_token => $token,
    nick         => 'name',
    roles        => [ $role_id ],
    mute         => 0,
    deaf         => 1,
);
```

| Method | Returns | Description |
|---|---|---|
| `add_guild_member($guild_id, $user_id, %opts)` | hash | `access_token` (required) / `nick` / `roles` / `mute` / `deaf` |

- When already a member, 204 (an empty hash) is returned

## Your own nickname (legacy endpoint)

```perl
$client->update_current_member_nick($guild_id, 'new name');
$client->update_current_member_nick($guild_id, undef);    # remove
```

| Method | Returns | Description |
|---|---|---|
| `update_current_member_nick($guild_id, $nick)` | hash | Changes only the nickname |

`modify_current_member(nick => ...)` does the same thing.

## Kick

```perl
$client->kick_guild_member($guild_id, $user_id, reason => 'rules violation');
```

- Returns `1` on success (204)
- Requires `KICK_MEMBERS`
- **Cannot be undone** (rejoining needs an invite)
- The difference from a ban is that they can rejoin

## Ban, unban, list

```perl
# ban (also deletes the last day of messages)
$client->ban_guild_member($guild_id, $user_id,
    delete_message_seconds => 86400, reason => 'spam');

# unban
$client->unban_guild_member($guild_id, $user_id, reason => 'cleared');

# list (limit 1–1,000)
my $bans = $client->get_guild_bans($guild_id, limit => 100);
my $ban  = $client->get_guild_ban($guild_id, $user_id);   # undef when not banned
```

| Method | Returns | Description |
|---|---|---|
| `ban_guild_member($guild_id, $user_id, %opts)` | `1` | `delete_message_seconds` is 0–604,800 |
| `unban_guild_member($guild_id, $user_id, %opts)` | `1` | Lift the ban |
| `get_guild_bans($guild_id, %opts)` | array | `limit` / `before` / `after` |
| `get_guild_ban($guild_id, $user_id)` | hash | One ban's info |

- Requires `BAN_MEMBERS`
- **A banned user cannot rejoin until unbanned**
- `get_guild_ban` returns `undef` for a non-banned user; `last_error` is 404
- Omitting `delete_message_seconds` keeps messages

## Prune

Bulk-kick members who have not logged in recently.

```perl
# count the targets only (default is 7 days)
my $count = $client->get_guild_prune_count($guild_id, days => 7);
print "$count->{pruned} people\n";

# execute (cannot be undone)
my $result = $client->begin_guild_prune($guild_id,
    days                => 7,
    compute_prune_count => 1,
    reason              => 'regular cleanup',
);
print "pruned $result->{pruned} people\n";
```

| Key | Description |
|---|---|
| `days` | 1–30 (default 7) |
| `include_roles` | Array of role IDs to include |
| `compute_prune_count` | Whether to count (`begin_guild_prune` only) |
| `reason` | Audit log reason |

- Requires `KICK_MEMBERS`
- **Executing cannot be undone**. The CLI only executes with `--compute`
- Bots, integrations, and admins are exempt

## Effective permissions

`Disperl::Permissions` computes permissions with roles and channel overwrites
applied.

```perl
use Disperl::Permissions qw(
    guild_permissions channel_permissions permission_names
);

my $guild  = $client->get_guild($guild_id);
my $member = $client->get_guild_member($guild_id, $user_id);

# whole guild (no channel overwrites)
my $bits = guild_permissions($guild, $member);
print "$_\n" for permission_names($bits);

# a specific channel (overwrites applied @everyone → roles → member)
my $channel = $client->get_channel($channel_id);
my $channel_bits = channel_permissions($guild, $member, $channel);
```

| Function | Description |
|---|---|
| `guild_permissions($guild, $member)` | ORs `@everyone` and held role permissions |
| `channel_permissions($guild, $member, $channel)` | Applies the channel's `permission_overwrites` |
| `all_permissions()` | A bitmask containing every known permission |

- With `ADMINISTRATOR`, it returns `all_permissions()` and ignores overwrites
- Overwrites apply in the order **@everyone → roles → member**
- Pass the `get_guild` / `GUILD_CREATE` hash as `$guild` and the
  `get_guild_member` hash as `$member`
- For name-to-bit mappings see [Channel management](channels.md#permission-bits)

### Server-side computation

You can also let Discord compute (`{ permissions => 'bit string' }` returns).

```perl
my $result = $client->get_guild_member_permissions($guild_id, $user_id);
print "$result->{permissions}\n";

# role (+ @everyone) guild permissions
my $role = $client->get_guild_role_permissions($guild_id, $role_id);
```

For per-channel and per-role computation see
[Channel management](channels.md#server-side-permission-computation).

## Required intents and permissions

| Operation | Requirement |
|---|---|
| Member list / fetch / search | `GUILD_MEMBERS` (Privileged Intent) |
| Nickname change | `MANAGE_NICKNAMES` (`CHANGE_NICKNAME` for yourself) |
| Role grant / revoke | `MANAGE_ROLES` |
| Kick / prune | `KICK_MEMBERS` |
| Ban / unban | `BAN_MEMBERS` |
| Timeout | `MODERATE_MEMBERS` |

- `GUILD_MEMBERS` must be enabled in the Developer Portal's Bot settings
- Without the intent, member APIs are limited or fail
- Kick / ban / prune are **irreversible**. In production add `reason` and
  verify the targets before running

## Related pages

- [Roles](roles.md)
- [Channel management](channels.md)
- [Audit log](audit-log.md)
- [Guilds / users / invites](guilds.md)
- [Gateway](gateway.md#intents)
- [Limits](limits.md)
- [CLI](cli.md)
