# Role management

Fetching, creating, editing, reordering, and deleting guild roles. For
effective permission computation see [Members](members.md#effective-permissions);
for channel-level permission overwrites see
[Channel management](channels.md#permission-overwrites).

## Table of contents

- [Fetching](#fetching)
- [Creation](#creation)
- [Editing](#editing)
- [Reordering](#reordering)
- [Deletion](#deletion)
- [Colors and icons](#colors-and-icons)
- [Required permissions and notes](#required-permissions-and-notes)
- [Related pages](#related-pages)

## Fetching

```perl
my $roles = $client->get_guild_roles($guild_id);
my $role  = $client->get_guild_role($guild_id, $role_id);
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_roles($guild_id)` | array | Role list |
| `get_guild_role($guild_id, $role_id)` | hash | One role |
| `get_guild_role_member_counts($guild_id)` | hash | `{ role_id => count }` (excluding `@everyone`) |

```perl
my $counts = $client->get_guild_role_member_counts($guild_id);
for my $role_id (sort { $counts->{$b} <=> $counts->{$a} } keys %$counts) {
    print "$role_id: $counts->{$role_id}\n";
}
```

Main role fields:

| Field | Description |
|---|---|
| `id` | Role ID. `@everyone` matches the guild ID |
| `name` | Role name |
| `permissions` | Permission bitmask (string) |
| `position` | Sort position; ties are ordered by ID |
| `color` | Deprecated single RGB color |
| `colors` | `primary_color` / `secondary_color` / `tertiary_color` |
| `hoist` | Show separately in the member list |
| `mentionable` | Whether it can be mentioned |
| `managed` | Managed by an integration |
| `icon` / `unicode_emoji` | Icon (requires `ROLE_ICONS` on the guild) |

## Creation

```perl
my $role = $client->create_guild_role(
    $guild_id,
    name        => 'moderator',
    permissions => ['VIEW_CHANNEL', 'MANAGE_MESSAGES'],
    color       => '#5865F2',
    hoist       => 1,
    mentionable => 1,
    reason      => 'for moderation',
);
```

| Key | Description |
|---|---|
| `name` | (required) 1–100 chars. Do not rely on the API default `"new role"` |
| `permissions` | Array of permission names, or a bitmask. Defaults to `0` |
| `color` | `#RRGGBB` / `0xRRGGBB` / integer (0–16,777,215) |
| `colors` | `{ primary_color => ..., secondary_color => ..., tertiary_color => ... }` |
| `hoist` | Show separately in the member list |
| `mentionable` | Whether it can be mentioned |
| `icon` | `data:image/...;base64,...` (requires `ROLE_ICONS` on the guild) |
| `unicode_emoji` | Unicode emoji for the role |
| `reason` | Audit log reason (up to 512 chars) |

- The role name is required locally; do not lean on Discord's default
- `permissions` absorbs the same name variations as
  [Channel management](channels.md#permission-bits)
- Created roles land at the bottom (just above `@everyone`). Move them with
  [Reordering](#reordering)

## Editing

```perl
$client->update_guild_role($guild_id, $role_id, name => 'new name');
$client->update_guild_role($guild_id, $role_id,
    permissions => ['VIEW_CHANNEL', 'SEND_MESSAGES']);
$client->update_guild_role($guild_id, $role_id, permissions => []);  # remove all permissions
$client->update_guild_role($guild_id, $role_id, icon => undef);      # remove the icon
```

| Key | Description |
|---|---|
| `name` | 1–100 chars |
| `permissions` | Array / bitmask; `[]` removes all |
| `color` | Integer / `#RRGGBB` / `0xRRGGBB` |
| `colors` | `primary_color` / `secondary_color` / `tertiary_color`; `undef` clears |
| `hoist` / `mentionable` | Booleans |
| `icon` | data URI, or `undef` to remove |
| `unicode_emoji` | String, or `undef` to remove |
| `reason` | Audit log reason |

- With no fields at all it `die`s (`no role fields to update`)
- Changing `@everyone`'s name or permissions affects all members — be careful

## Reordering

```perl
my $roles = $client->modify_guild_role_positions($guild_id, [
    { id => $role_id,   position => 3 },
    { id => $other_id,  position => 4 },
]);
```

| Key | Description |
|---|---|
| `id` | (required) Role ID |
| `position` | (required) Integer 0+ |

You can pass `reason` (audit log) as the 4th argument onwards.

```perl
$client->modify_guild_role_positions($guild_id, $positions,
    reason => 'reordered');
```

- Returns the **full role list after the change** on success
- The array cannot be empty
- You cannot move roles above your bot's highest role (a Discord limit)

## Deletion

```perl
$client->delete_guild_role($guild_id, $role_id, reason => 'no longer needed');
```

- Returns `1` on success (204)
- **Deletion cannot be undone**; members holding the role lose it
- `@everyone` cannot be deleted
- `managed` roles (integration-managed) cannot be deleted

## Colors and icons

`color` is deprecated but accepted for backwards compatibility. Prefer
`colors` in new code.

```perl
# single color
$client->create_guild_role($guild_id, name => 'red', color => '#FF0000');

# gradient (may require a guild boost)
$client->create_guild_role(
    $guild_id,
    name   => 'gradient',
    colors => {
        primary_color   => 0xFF0000,
        secondary_color => 0x00FF00,
        tertiary_color  => 0x0000FF,
    },
);

# icon (PNG / JPG / GIF / WebP)
$client->create_guild_role(
    $guild_id,
    name => 'with icon',
    icon => 'data:image/png;base64,...',
);

# Unicode emoji
$client->create_guild_role($guild_id, name => 'with emoji', unicode_emoji => '🔧');
```

- `#RRGGBB` / `0xRRGGBB` are converted to integers
- Icons accept only data URIs (the CLI converts from an image path)
- An icon and `unicode_emoji` cannot be set at the same time (a Discord limit)

## Required permissions and notes

| Operation | Permission |
|---|---|
| List / fetch | `MANAGE_ROLES` (some work with `VIEW_CHANNEL` etc.) |
| Create / edit / reorder / delete | `MANAGE_ROLES` |
| Grant / revoke on members | `MANAGE_ROLES` |

- The bot's highest role must be above the target role
- Roles with `ADMINISTRATOR` hold every permission and ignore channel overwrites
- Role deletion and permission changes are recorded in the audit log; adding
  `reason` makes tracking easier

## Related pages

- [Members](members.md)
- [Channel management](channels.md)
- [Audit log](audit-log.md)
- [Guilds / users / invites](guilds.md)
- [Limits](limits.md)
- [CLI](cli.md)
