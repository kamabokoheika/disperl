# Forums / media

Posting to Discord's forum and media channels. Posts are internally
**threads**, so once created they behave like normal threads.

For creating and configuring the channels themselves see
[Channel management](channels.md).

## Table of contents

- [Creating posts](#creating-posts)
- [Options](#options)
- [Body variations](#body-variations)
- [Attachments](#attachments)
- [Tags](#tags)
- [Channel forum settings](#channel-forum-settings)
- [Disperl::Forum](#disperlforum)
- [Related pages](#related-pages)

## Creating posts

```perl
my $post = $client->create_forum_post(
    $forum_channel_id,
    name    => 'Hello',
    content => 'introducing myself',
);

# the post's (thread's) channel ID is returned
print $post->{id};
```

`create_forum_post($channel_id, %opts)` returns the created thread's channel
object on success.

## Options

| Key | Default | Description |
|---|---|---|
| `name` | (required) | Post title (1–100 chars) |
| `content` | — | Body (up to 2,000 chars) |
| `message` | — | Specify the whole body (see below) |
| `embeds` / `components` / `attachments` / `poll` / `tts` / `allowed_mentions` / `flags` | — | Set the body parts directly |
| `applied_tags` | — | Array of tag IDs to apply (up to 5) |
| `auto_archive_duration` | — | 60 / 1440 / 4320 / 10080 (minutes) |
| `rate_limit_per_user` | — | Seconds between posts per user |
| `files` | — | Array of file paths to attach (up to 10) |
| `files_data` | — | Array of in-memory attachments (`{ filename, data, content_type? }`) |
| `reason` | — | Audit log reason (up to 512 chars) |

- `files` and `files_data` cannot be combined
- You need **either** a body (`content` etc.) **or** `files` / `files_data`
- `type` is not sent (forum / media posts are always public threads)

## Body variations

You can use the same parts as a normal message.

```perl
# pass content directly
$client->create_forum_post($forum, name => 'Notice', content => 'the body');

# pass embeds directly
$client->create_forum_post($forum,
    name   => 'With embed',
    embeds => [ { title => 'Title', description => 'Body', color => 0x5865F2 } ],
);

# specify everything with message
$client->create_forum_post($forum,
    name    => 'all at once',
    message => {
        content    => 'the body',
        embeds     => [ { description => 'extra' } ],
        components => [ ... ],
    },
);
```

- Individual keys (`content` / `embeds` / `components` ...) cannot be combined with `message`
- With `components_v2_flag()` (`1 << 15`) in `flags`, `content` / `embeds` are
  unavailable (the same restriction as [Components V2](components.md))

## Attachments

Media channels **require media in the first post**. Use `files` / `files_data`.

```perl
# attach from paths
$client->create_forum_post($forum,
    name  => 'Screenshots',
    files => [ 'shot1.png', 'shot2.png' ],
);

# attach in-memory data
$client->create_forum_post($forum,
    name       => 'Log',
    content    => 'here is the output',
    files_data => [
        { filename => 'log.txt', data => $log, content_type => 'text/plain' },
    ],
);
```

- Up to 10; sent as multipart/form-data like `send_files`
- You can post files alone, without a body

## Tags

Forum tags go into `applied_tags` as an array of IDs.

```perl
my $post = $client->create_forum_post($forum,
    name         => 'Resolved question',
    content      => 'body',
    applied_tags => [ $tag_id1, $tag_id2 ],
);
```

- Up to 5 per post; duplicates are removed automatically
- Tag IDs are in `$client->get_channel($forum)->{available_tags}`

```perl
my $channel = $client->get_channel($forum);
for my $tag (@{ $channel->{available_tags} || [] }) {
    print "$tag->{id}  $tag->{name}\n";
}
```

## Channel forum settings

Forum-channel-specific settings go through `update_channel` (see
[Channel management](channels.md)).

```perl
$client->update_channel($forum,
    available_tags       => [
        { name => 'question' },
        { name => 'resolved', moderated => JSON::PP::true },
    ],
    default_reaction_emoji => { emoji_name => "\x{1F44D}" },
    default_forum_layout   => 'gallery',       # not_set / list / gallery
    default_sort_order     => 'creation_date', # latest_activity / creation_date
);
```

| Key | Values |
|---|---|
| `available_tags` | Array of tag definitions (max 20, names up to 20 chars) |
| `default_reaction_emoji` | Hash for the default reaction |
| `default_forum_layout` | `not_set` (0) / `list` (1) / `gallery` (2) |
| `default_sort_order` | `latest_activity` (0) / `creation_date` (1) |

## Disperl::Forum

A module bundling forum-specific type conversions and tag validation.

```perl
use Disperl::Forum qw(
    forum_layout_map forum_layout_name forum_layout_value
    forum_sort_order_map forum_sort_order_name forum_sort_order_value
    forum_applied_tags forum_available_tags forum_max_applied_tags
);

forum_layout_value('gallery');        # 2
forum_layout_name(2);                 # GALLERY
forum_sort_order_value('creation_date'); # 1
forum_max_applied_tags();             # 5
```

| Function | Description |
|---|---|
| `forum_layout_map()` / `forum_sort_order_map()` | name => value maps |
| `forum_layout_value($name)` / `forum_sort_order_value($name)` | Convert a name (numbers OK) to a value; unknown ones `die` |
| `forum_layout_name($value)` / `forum_sort_order_name($value)` | Convert a value to a name; unknown ones give `undef` |
| `forum_applied_tags($ids)` | Validate and normalize applied tag arrays |
| `forum_available_tags($tags)` | Validate tag definition arrays |

Names absorb case and whitespace / hyphen / underscore differences
(`Not Set` / `creation-date`, etc.).

## Related pages

- [Channel management](channels.md)
- [Threads](threads.md)
- [Messages](messages.md)
- [Limits](limits.md)
- [CLI](cli.md)
