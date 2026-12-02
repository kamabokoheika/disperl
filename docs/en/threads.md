# Threads

Threads are a kind of channel, so once created you can post directly with
`send_message($thread_id, ...)`.

## Table of contents

- [Creation](#creation)
- [Listing](#listing)
- [Joining and leaving](#joining-and-leaving)
- [Members](#members)
- [Update, archive, delete](#update-archive-delete)
- [Related pages](#related-pages)

## Creation

```perl
my $thread = $client->create_thread($channel, name => 'Topic', type => 'public');
$client->send_message($thread->{id}, 'the first post in the thread');

# from an existing message
$client->create_thread_from_message($channel, $message_id, name => 'about this');
```

Options for `create_thread`:

| Key | Default | Description |
|---|---|---|
| `name` | (required) | Thread name |
| `type` | `public` | `public` (11) / `private` (12) |
| `auto_archive_duration` | — | 60 / 1440 / 4320 / 10080 (minutes) |
| `rate_limit_per_user` | — | Seconds between posts per user |
| `applied_tags` | — | Array of tag IDs to apply (up to 5, for forums) |
| `invitable` | — | Whether non-moderators can invite to a private thread |
| `message` / `content` / `embeds` / `components` | — | The first post (for forums / media) |

`create_thread_from_message` does not accept `type` (threads from existing
messages are public only). `auto_archive_duration` `die`s unless it is
60 / 1440 / 4320 / 10080.

> Posts to forum / media channels can also be made with `create_thread`, but
> [`create_forum_post`](forums.md#creating-posts) is more convenient when you
> want to handle the body and tags together.

## Listing

```perl
# the guild's active threads ({ threads => [...], members => [...] })
my $active = $client->get_active_threads($guild_id);

# archived ({ threads, members, has_more })
my $public  = $client->get_archived_threads($channel, limit => 50);
my $private = $client->get_archived_threads($channel, private => 1);

# archive of private threads you joined
my $mine = $client->get_joined_private_archived_threads($channel);
```

| Method | Returns | Description |
|---|---|---|
| `get_active_threads($guild_id)` | `{ threads, members }` | The guild's active threads |
| `get_archived_threads($channel_id, %opts)` | `{ threads, members, has_more }` | `private` / `before` / `limit` |
| `get_joined_private_archived_threads($channel_id, %opts)` | same | Private threads you joined |

- `limit` is `1..100`
- `before` is an archive timestamp (e.g. `2026-01-01T00:00:00Z`)
- `private => 1` fetches the private-thread archive

## Joining and leaving

```perl
$client->join_thread($thread_id);
$client->leave_thread($thread_id);

# add / remove other users
$client->add_thread_member($thread_id, $user_id);
$client->remove_thread_member($thread_id, $user_id);
```

All return `1` on success.

## Members

```perl
my $members = $client->get_thread_members($thread_id, with_member => 1, limit => 100);
my $member  = $client->get_thread_member($thread_id, $user_id, with_member => 1);
```

| Method | Returns | Options |
|---|---|---|
| `get_thread_members($thread_id, %opts)` | array | `with_member` / `after` / `limit` (1..100) |
| `get_thread_member($thread_id, $user_id, %opts)` | hash | `with_member` |

`get_thread_member` returns `undef` for a user who has not joined
(`last_error` holds the 404).

> `get_thread_members` is limited unless the bot has `GUILD_MEMBERS`
> (Privileged Intent) enabled.

## Update, archive, delete

```perl
$client->update_thread($thread_id, name => 'new name');
$client->update_thread($thread_id, archived => 1, locked => 1);
$client->update_thread($thread_id, auto_archive_duration => 1440, applied_tags => \@tag_ids);

$client->archive_thread($thread_id);     # same as update_thread(archived => 1)
$client->unarchive_thread($thread_id);   # same as update_thread(archived => 0)
$client->delete_channel($thread_id);     # thread deletion uses this API too
```

Keys accepted by `update_thread`:

| Key | Validation |
|---|---|
| `name` | 1–100 chars |
| `archived` / `locked` / `invitable` | booleans (converted to JSON true/false) |
| `auto_archive_duration` | 60 / 1440 / 4320 / 10080 |
| `rate_limit_per_user` | 0–21600 |
| `flags` | integer |
| `applied_tags` | array |

- With no fields at all it `die`s (`no thread fields to update`)
- `delete_channel` also deletes **channels that are not threads**. Be careful
  with permissions

## Related pages

- [Client](client.md)
- [Messages](messages.md)
- [Forums / media](forums.md)
- [Limits](limits.md)
