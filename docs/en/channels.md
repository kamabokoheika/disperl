# Channel management

Creating, editing, reordering, permission overwrites, and deleting guild
channels. For basic operations like sending messages see [Client](client.md);
for threads see [Threads](threads.md).

## Table of contents

- [Creation](#creation)
- [Editing](#editing)
- [Reordering](#reordering)
- [Permission overwrites](#permission-overwrites)
- [Permission bits](#permission-bits)
- [Deletion](#deletion)
- [Channel invites](#channel-invites)
- [Following announcements](#following-announcements)
- [Voice channel status](#voice-channel-status)
- [Voice states](#voice-states)
- [Related pages](#related-pages)

## Creation

```perl
my $channel = $client->create_guild_channel(
    $guild_id,
    name  => 'chat',
    type  => 'text',
    topic => 'a place to chat freely',
);
```

Options for `create_guild_channel($guild_id, %opts)`:

| Key | Description |
|---|---|
| `name` | (required) 1–100 chars |
| `type` | `text` / `voice` / `category` / `announcement` / `stage` / `forum` / `media`. Default `text` |
| `topic` | Up to 4,096 chars (text channels are 1,024 on Discord's side) |
| `nsfw` | Make it an age-restricted channel |
| `parent_id` | Category ID to belong to |
| `position` | Sort position |
| `rate_limit_per_user` | Slowmode (0–21,600 seconds) |
| `bitrate` | Voice bitrate (8,000+) |
| `user_limit` | Voice user cap (0–10,000) |
| `permission_overwrites` | Array of permission overwrites |
| `default_auto_archive_duration` | 60 / 1440 / 4320 / 10080 |
| `reason` | Audit log reason (up to 512 chars) |

- Threads (types 10–12) and DMs (1, 3) cannot be created (`die`)
- Requires the `MANAGE_CHANNELS` permission

## Editing

```perl
$client->update_channel($channel_id, name => 'new name');
$client->update_channel($channel_id, topic => 'new topic', nsfw => 1);
$client->update_channel($channel_id, parent_id => undef);       # remove from the category
$client->update_channel($channel_id, topic => undef);           # clear the topic
$client->update_channel($channel_id, rate_limit_per_user => 10); # slowmode
```

| Key | Description |
|---|---|
| `name` | 1–100 chars |
| `type` | Only text ↔ announcement conversions (a Discord-side limit) |
| `topic` | String, or `undef` to clear |
| `nsfw` | Boolean |
| `position` | Sort position |
| `parent_id` | String, or `undef` to uncatgorize |
| `rate_limit_per_user` | 0–21,600 |
| `bitrate` / `user_limit` | Voice settings |
| `rtc_region` | String, or `undef` for automatic |
| `video_quality_mode` | `auto` (1) / `full` (2) |
| `default_auto_archive_duration` | 60 / 1440 / 4320 / 10080 |
| `default_thread_rate_limit_per_user` | 0–21,600 |
| `flags` | Integer |
| `available_tags` | Forum tags (max 20, names up to 20 chars) |
| `default_reaction_emoji` | The forum's default reaction |
| `default_sort_order` | `latest_activity` (0) / `creation_date` (1) |
| `default_forum_layout` | `not_set` (0) / `list` (1) / `gallery` (2) |
| `permission_overwrites` | Array; `[]` clears all |
| `reason` | Audit log reason |

- With no fields at all it `die`s (`no channel fields to update`)
- Changing permission overwrites also requires `MANAGE_ROLES`

## Reordering

```perl
$client->modify_channel_positions($guild_id, [
    { id => $channel_id, position => 1 },
    { id => $other_id,   position => 2, parent_id => $category_id },
]);
```

| Key | Description |
|---|---|
| `id` | (required) Channel ID |
| `position` | (required) Integer 0+ |
| `parent_id` | Category; `undef` removes it |
| `lock_permissions` | Sync with the category's permissions |

- Returns `1` on success (204)
- The array cannot be empty

## Permission overwrites

```perl
# deny "view channel" for a role
$client->edit_channel_permissions($channel_id, $role_id,
    type => 'role',
    deny => ['VIEW_CHANNEL'],
);

# allow "view channel" and "send messages" for a member
$client->edit_channel_permissions($channel_id, $user_id,
    type  => 'member',
    allow => ['VIEW_CHANNEL', 'SEND_MESSAGES'],
);

# delete an overwrite
$client->delete_channel_permission($channel_id, $role_id);
```

`edit_channel_permissions($channel_id, $overwrite_id, %opts)`:

| Key | Description |
|---|---|
| `type` | `role` (0) / `member` (1). Default `role` |
| `allow` | Permissions to allow: a number or an array of permission names |
| `deny` | Permissions to deny: a number or an array of permission names |
| `reason` | Audit log reason |

> **Omitted `allow` / `deny` are sent as `0`** (a Discord behavior). To add a
> deny while keeping existing allows, pass `allow` explicitly too.

```perl
# pass both to keep the existing allow
$client->edit_channel_permissions($channel_id, $role_id,
    allow => ['VIEW_CHANNEL'],
    deny  => ['SEND_MESSAGES'],
);
```

Permission names absorb case and whitespace / hyphen / underscore differences
(`view channel` / `SEND-MESSAGES`, etc.).

## Permission bits

`Disperl::Permissions` converts between names and bitmasks.

```perl
use Disperl::Permissions qw(
    permission_bits permission_names permission_map
    guild_permissions channel_permissions
);

my $bits = permission_bits(qw(VIEW_CHANNEL SEND_MESSAGES));    # 3072
my @names = permission_names($member->{permissions});           # list of names
my $map   = permission_map();                                   # the whole map

# effective permissions with role and channel overwrites applied
my $guild_bits   = guild_permissions($guild, $member);
my $channel_bits = channel_permissions($guild, $member, $channel);
```

| Function | Description |
|---|---|
| `permission_bits(@names)` | Convert permission names (or an arrayref) to a bitmask |
| `permission_names($bits)` | Return the permission names included in a bitmask |
| `permission_map()` | The full `{ name => bit position }` map |
| `guild_permissions($guild, $member)` | Effective permissions for the whole guild (`ADMINISTRATOR` grants everything) |
| `channel_permissions($guild, $member, $channel)` | Effective permissions in the channel with overwrites applied |

Notable permissions:

| Name | Bit |
|---|---|
| `VIEW_CHANNEL` | 10 |
| `SEND_MESSAGES` | 11 |
| `MANAGE_CHANNELS` | 4 |
| `MANAGE_ROLES` | 28 |
| `MANAGE_MESSAGES` | 13 |
| `ADMINISTRATOR` | 3 |
| `CREATE_EVENTS` | 44 |
| `MANAGE_EVENTS` | 33 |

`perl test.pl permissions` prints all 53 names.

### Server-side permission computation

`Disperl::Permissions` computes locally, but you can also let Discord compute.

```perl
# effective permissions in the guild
my $guild_perms = $client->get_guild_member_permissions($guild_id, $user_id);

# effective permissions in the channel (roles + overwrites)
my $member_perms = $client->get_channel_member_permissions($channel_id, $user_id);
my $role_perms   = $client->get_channel_role_permissions($channel_id, $role_id);

# remove implicit (do not apply the VIEW_CHANNEL / CONNECT mask)
$client->get_channel_member_permissions($channel_id, $user_id, implicit => 0);
```

The result is `{ permissions => 'bit string' }`.

| Method | Description |
|---|---|
| `get_guild_member_permissions($guild_id, $user_id)` | Effective permissions for the guild |
| `get_channel_member_permissions($channel_id, $user_id, %opts)` | Effective permissions in the channel. Supports `implicit` |
| `get_channel_role_permissions($channel_id, $role_id, %opts)` | Effective permissions for a role + `@everyone`. Supports `implicit` |

- `implicit` defaults to `true` on Discord's side (when the target is not a bot)
- Convert the bit string to names with `permission_names($bits)`

## Deletion

```perl
$client->delete_channel($channel_id, reason => 'no longer needed');
```

- Returns `1` on success
- **Deleting a guild channel cannot be undone**
- Thread deletion uses the same method
- Deleting a category does not delete its children (they just lose the category)

## Channel invites

```perl
my $invites = $client->get_channel_invites($channel_id);
for my $invite (@$invites) {
    print "$invite->{code} ($invite->{uses} / $invite->{max_uses})\n";
}
```

For creating and deleting invites see [Guilds / users / invites](guilds.md).

## Following announcements

Following an announcement channel with a webhook channel auto-forwards its
posts (requires `MANAGE_WEBHOOKS`).

```perl
my $follow = $client->follow_channel($announcement_channel_id, $webhook_channel_id);
print "$follow->{channel_id} -> $follow->{webhook_id}\n";
```

To publish forwarded messages to other channels, use
[crosspost](client.md#publishing-announcements).

## Voice channel status

Voice channels can display a status like "in a meeting".

```perl
my $status = $client->get_channel_voice_status($channel_id);   # { status => ... }
print $status->{status};

$client->set_channel_voice_status($channel_id, 'in a meeting');   # 1 on success
$client->delete_channel_voice_status($channel_id);          # remove it
```

| Method | Returns | Description |
|---|---|---|
| `get_channel_voice_status($channel_id)` | hash | `{ status }` |
| `set_channel_voice_status($channel_id, $status)` | `1` | 1–500 chars |
| `delete_channel_voice_status($channel_id)` | `1` | Remove the status |

- Non-voice channels are an API error
- `set_channel_voice_status` / `delete_channel_voice_status` support `reason` (audit log)
- `set_channel_voice_status($channel_id, undef)` also clears it

> **Spec change (as of 2026)**: the official docs describe **PUT only**
> (clearing with `status: null`). `get_channel_voice_status` /
> `delete_channel_voice_status` remain as legacy helpers. You can also fetch
> via the Gateway's `VOICE_CHANNEL_STATUS_UPDATE` or op 43 (`request_channel_info`).

## Voice states

```perl
my $me      = $client->get_current_user_voice_state($guild_id);
my $someone = $client->get_user_voice_state($guild_id, $user_id);

# request to speak on stage / suppress
$client->update_current_user_voice_state($guild_id,
    channel_id                 => $stage_channel_id,
    request_to_speak_timestamp => '2026-12-01T20:00:00Z',
);
$client->update_user_voice_state($guild_id, $user_id,
    channel_id => $stage_channel_id,
    suppress   => 1,
);
```

| Method | Returns | Description |
|---|---|---|
| `get_current_user_voice_state($guild_id)` | hash | Your own voice state |
| `get_user_voice_state($guild_id, $user_id)` | hash | A user's voice state |
| `update_current_user_voice_state($guild_id, %opts)` | `1` | `channel_id` / `suppress` / `request_to_speak_timestamp` |
| `update_user_voice_state($guild_id, $user_id, %opts)` | `1` | `channel_id` / `suppress` (requires `MUTE_MEMBERS`) |

- These target stage channels (you get `404 Unknown Voice State` if not connected)
- Voice connections (joining / leaving VCs) are out of scope (see the
  [implementation coverage](../../README.md#実装範囲) in the Japanese README)

## Related pages

- [Client](client.md)
- [Threads](threads.md)
- [Forums / media](forums.md)
- [Guilds / users / invites](guilds.md)
- [Roles](roles.md)
- [Members](members.md)
- [Audit log](audit-log.md)
- [Scheduled events](events.md)
- [Limits](limits.md)
- [CLI](cli.md)
