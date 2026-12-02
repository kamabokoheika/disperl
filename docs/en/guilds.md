# Guilds, users, invites

DMs, user info, guild info, and invite links.

## Table of contents

- [DMs](#dms)
- [Users and channels](#users-and-channels)
- [Guilds](#guilds)
- [Invites](#invites)
- [Related pages](#related-pages)

## DMs

```perl
my $dm = $client->create_dm($user_id);    # open a DM channel
$client->send_message($dm->{id}, 'hello');
```

`create_dm` returns the existing channel when a DM already exists. Pass the
returned `id` straight to `send_message`.

### Group DMs

Group DMs need `gdm.join` access tokens for each user.

```perl
my $gdm = $client->create_group_dm(
    access_tokens => [ $token1, $token2 ],
    nicks         => { $user_id => 'name' },
);

$client->add_group_dm_recipient($gdm->{id}, $user_id,
    access_token => $token, nick => 'name');
$client->remove_group_dm_recipient($gdm->{id}, $user_id);
```

| Method | Returns | Description |
|---|---|---|
| `create_group_dm(%opts)` | hash | `access_tokens` (required) / `nicks` |
| `add_group_dm_recipient($channel_id, $user_id, %opts)` | `1` | `access_token` (required) / `nick` |
| `remove_group_dm_recipient($channel_id, $user_id)` | `1` | Remove |

## Users and channels

| Method | Returns | Description |
|---|---|---|
| `get_current_user()` | hash | `GET /users/@me`. Useful to verify the token |
| `modify_current_user(%opts)` | hash | Change the bot's own name / icon / banner |
| `get_user($user_id)` | hash | User info |
| `get_channel($channel_id)` | hash | Channel info (threads too) |

```perl
my $me = $client->get_current_user or die "bad token\n";
print "$me->{username} ($me->{id})\n";

# change the bot's profile (username changes are heavily rate limited)
$client->modify_current_user(username => 'disperl');
$client->modify_current_user(avatar => 'icon.png');
$client->modify_current_user(avatar => undef);    # remove the icon
```

`modify_current_user`'s `avatar` / `banner` take a file path or a data URI;
`undef` removes them.

## Guilds

| Method | Returns | Description |
|---|---|---|
| `get_guild($guild_id, %opts)` | hash | Guild info; `with_counts => 1` adds approximate member counts |
| `get_guild_channels($guild_id)` | array | Channel list |
| `get_guild_roles($guild_id)` | array | Role list (details: [Roles](roles.md)) |
| `get_guild_members($guild_id, %opts)` | array | Member list (needs `GUILD_MEMBERS`; details: [Members](members.md)) |
| `get_guild_member($guild_id, $user_id)` | hash | One member (needs `GUILD_MEMBERS`) |

```perl
my $channels = $client->get_guild_channels($guild_id);
my $roles    = $client->get_guild_roles($guild_id);
my $members  = $client->get_guild_members($guild_id, limit => 100, after => $user_id);
```

- `get_guild_members`'s `limit` is 1–1000 (Discord's cap); page with `after`
- `GUILD_MEMBERS` is a **Privileged Intent**; enable it in the Developer Portal
- Member APIs are limited or fail without the intent

For changing guild settings (`update_guild`), the welcome screen, and
onboarding see [Guild settings](guild-settings.md).

## Invites

```perl
my $invite = $client->create_invite($channel, max_age => 86400, max_uses => 10);
print "https://discord.gg/$invite->{code}\n";

my $info = $client->get_invite($invite->{code}, with_counts => 1);   # no auth

$client->get_invites($guild_id);     # the guild's invites
$client->delete_invite($code);       # delete an invite
```

Options for `create_invite`:

| Key | Description |
|---|---|
| `max_age` | Lifetime in seconds (`0` = never expires) |
| `max_uses` | Max uses (`0` = unlimited) |
| `temporary` | Temporary membership (kicked on logout) |
| `unique` | Always create a new code even for identical settings |
| `target_type` / `target_user_id` / `target_application_id` | Targeted invites |
| `target_user_ids` | Users allowed to join (up to 1000) |
| `role_ids` | Roles granted on join (requires `MANAGE_ROLES`) |
| `target_users_file` / `target_users_data` | CSV of joinable users (multipart) |

`target_user_ids` and `target_users_file` / `target_users_data` cannot be
combined.

### Target users (Community Invites)

You can restrict an invite to specific users. Add, remove, bulk operations,
and CSV import are supported.

```perl
my $csv = $client->get_invite_target_users($invite->{code});   # CSV string

$client->add_invite_target_user($invite->{code}, $user_id);
$client->remove_invite_target_user($invite->{code}, $user_id);

$client->bulk_add_invite_target_users($invite->{code}, [ $id1, $id2 ]);
$client->bulk_delete_invite_target_users($invite->{code}, [ $id1 ]);

# replace everything with a CSV (async job)
$client->update_invite_target_users($invite->{code}, file => 'users.csv');
$client->update_invite_target_users($invite->{code}, data => "111\n222\n");

my $job = $client->get_invite_target_users_job_status($invite->{code});
print "$job->{processed_users} / $job->{total_users}\n";
```

| Method | Returns | Description |
|---|---|---|
| `get_invite_target_users($code)` | CSV string | CSV with a `user_id` header |
| `add_invite_target_user($code, $user_id)` | `1` | Add one |
| `remove_invite_target_user($code, $user_id)` | `1` | Remove one |
| `bulk_add_invite_target_users($code, \@ids)` | `1` | Up to 1000 |
| `bulk_delete_invite_target_users($code, \@ids)` | `1` | Up to 1000 |
| `update_invite_target_users($code, %opts)` | `1` | Replace the CSV via `file` or `data` |
| `get_invite_target_users_job_status($code)` | hash | `status` / `processed_users` / `total_users` / `error_message` |

- CSV import is **asynchronous**; check completion with
  `get_invite_target_users_job_status`
- The invoker must be the invite creator or hold `MANAGE_GUILD`

Options for `get_invite`:

| Key | Description |
|---|---|
| `with_counts` | Include member counts etc. |
| `with_expiration` | Include the expiration |
| `guild_scheduled_event_id` | Invite with a scheduled event |

- `get_invite` sends **no Authorization header** (a public endpoint)
- Creating invites requires the `CREATE_INSTANT_INVITE` permission
- Expired / deleted codes are `404` (code `10006` etc.)

## Related pages

- [Client](client.md)
- [Guild settings](guild-settings.md)
- [Roles](roles.md)
- [Members](members.md)
- [Audit log](audit-log.md)
- [Webhooks](webhooks.md)
- [Messages](messages.md)
