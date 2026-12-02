# Messages (content, embeds, attachments, polls)

The `%opts` passed to `send_message` / `edit_message`, plus the attachment and
poll specs.

## Table of contents

- [Common options](#common-options)
- [Content rules](#content-rules)
- [Embeds](#embeds)
- [Replies, TTS, mentions](#replies-tts-mentions)
- [Attachments](#attachments)
- [Polls](#polls)
- [Guild search](#guild-search)
- [Related pages](#related-pages)

## Common options

```perl
$client->send_message($channel_id, $content, \%opts);
$client->edit_message($channel_id, $message_id, $content, \%opts);
```

| Key | Example | Description |
|---|---|---|
| `embeds` | `[{ title => '...', description => '...' }]` | Embeds. `content` optional |
| `components` | `[ action_row(button(...)) ]` | Buttons / selects / Components V2 ([components.md](components.md)) |
| `flags` | `components_v2_flag()` | Message flags. Required for V2 |
| `reply_to` | `'123456789012345678'` | Message ID to reply to |
| `fail_if_not_exists` | `0` | Whether to fail when the `reply_to` target is gone (Discord defaults to true) |
| `tts` | `1` | Text-to-speech message |
| `sticker_ids` | `['123456789012345678']` | Stickers (up to 3). Can be sent alone |
| `nonce` | `'abc123'` | Deduplication value (up to 25 chars) |
| `enforce_nonce` | `1` | Reject duplicates of the same `nonce` |
| `poll` | `{ question => '...', answers => [...] }` | Native poll. `content` optional |
| `attachments` | `[{ id => '...', description => '...' }]` | Keep attachments on edit / `[]` removes them |
| `allowed_mentions` | `{ parse => ['users'] }` | Change mention settings for this call only |

The payload requires at least one of `content` / `embeds` / `components` /
`poll` / `sticker_ids`. With Components V2 (`flags => components_v2_flag()`)
you cannot combine `content` / `embeds` (`die`). With none of them it `die`s
before sending (attachment methods are the exception — they can send
attachments alone).

> `attachments` is **for editing**. To keep existing attachments pass
> `[{ id => ... }]`; to remove them pass `[]`.

## Content rules

- The limit is **2,000 characters**; over that it `die`s before sending
- Length is counted in Perl characters (code points)
- Sent encoded as UTF-8 bytes (non-ASCII and emoji fine)
- Newlines and Markdown pass through as-is

## Embeds

```perl
my $message = $client->send_message($channel, undef, {
    embeds => [{
        title       => 'Title',
        description => 'Description',
        color       => 0x5865F2,
        fields      => [
            { name => 'Field', value => 'Value', inline => JSON::PP::true },
        ],
        footer => { text => 'Footer' },
    }],
});
```

The following limits are validated before sending, and violations `die`
(shared by `send_message` / `edit_message` / `send_file` / `reply_interaction` etc.):

| Item | Limit |
|---|---|
| Number of embeds | 10 |
| `title` | 256 chars |
| `description` | 4,096 chars |
| Number of `fields` | 25 |
| `fields[].name` | 256 chars |
| `fields[].value` | 1,024 chars |
| `footer.text` | 2,048 chars |
| `author.name` | 256 chars |
| Total characters across all embeds | 6,000 chars |

- Lengths are counted in UTF-8 characters (code points)
- `fields[].name` and `fields[].value` are required
- `footer` requires `footer.text`; `author` requires `author.name`
- `embeds => []` is valid as "remove the embeds" (e.g. on edit)

## Replies, TTS, mentions

```perl
# reply
$client->send_message($channel, 'a reply', { reply_to => $message_id });

# fail if the target is gone
$client->send_message($channel, 'a reply', {
    reply_to            => $message_id,
    fail_if_not_exists  => 0,
});

# text to speech
$client->send_message($channel, 'listen up', { tts => 1 });

# stickers (up to 3)
$client->send_message($channel, undef, { sticker_ids => [ $sticker_id ] });

# prevent duplicate sends
$client->send_message($channel, 'only once', { nonce => 'abc123', enforce_nonce => 1 });

# allow user mentions on this message only
$client->send_message($channel, '<@123> hello', {
    allowed_mentions => { parse => ['users'] },
});
```

`allowed_mentions` defaults to `{ parse => [] }` (mentions are not resolved).
Passing `undef` restores Discord's default.

```perl
$client->send_message($channel, '<@123> <@&456>', {
    allowed_mentions => {
        parse        => ['users'],      # users / roles / everyone
        users        => ['123'],        # individually allowed user IDs
        roles        => ['456'],
        replied_user => 1,              # allow mentioning the reply target
    },
});
```

- `parse` values are lower-cased (`USERS` is fine). Unknown values `die`
- `users` / `roles` IDs are normalized to strings
- `replied_user` is converted to a boolean
- Wrong types (e.g. a non-array `roles`) `die` before sending

## Attachments

multipart/form-data is assembled by hand, so no extra modules are needed.

`send_message` / `edit_message` also accept `files` / `files_data`
(same syntax as `send_file*`; attachment metadata is generated automatically).

```perl
# integrated into send_message (both are equivalent)
$client->send_message($channel, 'here is the log', { files => ['memo.txt'] });
$client->send_message($channel, undef, {
    files_data => [ { filename => 'a.txt', data => "hello\n" } ],
});
```

```perl
# attach a file
my $m = $client->send_file($channel, 'memo.txt', content => 'the log');

# rename it / send the attachment without a body
$client->send_file($channel, 'image.png', filename => 'renamed.png');

# attach in-memory data
$client->send_file_data($channel, 'log.csv', "a,b\n1,2\n", content => 'CSV');

# multiple files at once (up to 10)
$client->send_files($channel, ['a.txt', 'b.png'], content => '2 files');

# override name or MIME type per file
$client->send_files($channel, [
    'a.txt',
    { path => 'b.png', filename => 'c.png', content_type => 'image/png' },
], content => '2 files');

# multiple in-memory blobs
$client->send_files_data($channel, [
    { filename => 'a.txt',  data => "hello\n" },
    { filename => 'b.json', data => '{"ok":true}', content_type => 'application/json' },
], content => '2 files');
```

| Method | Description |
|---|---|
| `send_message($channel_id, $content, { files => [...] })` | Send with attachments (integrated) |
| `edit_message($channel_id, $message_id, $content, { files => [...] })` | Edit with attachments |
| `send_file($channel_id, $path, %opts)` | Read and attach a file. `content` / `embeds` / `reply_to` / `tts` / `components` / `allowed_mentions` available |
| `send_file_data($channel_id, $filename, $bytes, %opts)` | Attach raw bytes |
| `send_files($channel_id, \@paths, %opts)` | Multiple attachments; elements are paths or `{ path, filename?, content_type? }` |
| `send_files_data($channel_id, \@files, %opts)` | Attach an array of `{ filename, data, content_type? }` |

Rules:

- **Up to 10 files** per message (over that it `die`s before sending)
- On send (create) `attachments` is generated automatically
  (`[{ id => '0', filename => 'memo.txt' }, ...]`). An explicit `attachments` wins
- On **edit** it is not generated (to preserve existing attachments). Pass
  `attachments` explicitly when replacing them
- `filename` overrides the sent file name (defaults to the path's basename)
- `content_type` sets the MIME type explicitly (guessed from the extension otherwise)
- The body (`content`) is optional (attachments can be sent alone)
- `"` and newlines in file names are replaced with `_` (prevents multipart header breakage)
- Discord's size limit depends on the server's settings (over the limit is an API error)

MIME guessing from extensions (falls back to `application/octet-stream`):

| Extension | MIME |
|---|---|
| `txt` / `log` | `text/plain` |
| `md` | `text/markdown` |
| `json` | `application/json` |
| `csv` / `tsv` | `text/csv` / `text/tab-separated-values` |
| `html` / `htm` / `css` / `js` | `text/*` |
| `xml` / `yaml` / `yml` / `toml` / `sql` | `application/*` |
| `png` / `apng` / `jpg` / `jpeg` / `jfif` / `gif` / `webp` / `avif` / `heic` / `heif` / `bmp` / `tif` / `tiff` / `ico` / `svg` | `image/*` |
| `pdf` / `zip` / `gz` / `tar` / `7z` / `rar` | `application/*` |
| `mp3` / `ogg` / `oga` / `opus` / `wav` / `flac` / `m4a` / `aac` | `audio/*` |
| `mp4` / `m4v` / `mov` / `mkv` / `avi` / `webm` | `video/*` |

## Polls

Discord's native polls. Passing `poll` allows sending without a body.

```perl
my $message = $client->send_message($channel, undef, {
    poll => {
        question    => 'Which do you like?',
        answers     => [ 'Cats', 'Dogs' ],
        duration    => 24,        # hours (1–768; Discord's default if omitted)
        multiselect => 1,         # allow multiple choices (allow_multiselect also works)
        layout_type => 'default', # layout (default = 1)
    },
});

# end the poll (returns the message with results)
my $ended = $client->end_poll($channel, $message->{id});

# users who voted for a specific answer
my $answer_id = $message->{poll}{answers}[0]{answer_id};
my $voters = $client->get_poll_answer_voters(
    $channel, $message->{id}, $answer_id, limit => 100,
);
```

| Method | Description |
|---|---|
| `send_message($channel_id, undef, { poll => {...} })` | Message with a poll (**create only**) |
| `end_poll($channel_id, $message_id)` | End the poll; returns the message with results |
| `get_poll_answer_voters($channel_id, $message_id, $answer_id, %opts)` | `{ users => [...] }`. `limit` (default 25, 1..100) / `after` |

Poll spec forms:

| Item | Accepted forms |
|---|---|
| `question` | a string, or `{ text => '...' }` |
| `answers` elements | a string, `{ text => '...', emoji => {...} }`, `{ poll_media => { text => '...', emoji => {...} } }` |

Limits (validated before sending):

| Item | Limit |
|---|---|
| Question | 300 chars |
| Number of answers | 2–10 |
| Each answer | 55 chars |
| `duration` | 1–768 hours |

- Results land in `$message->{poll}{results}{answer_counts}`
- Polls can be specified **only at creation** (not editable later)

## Guild search

Search messages within a guild (requires `READ_MESSAGE_HISTORY` and
**`MESSAGE_CONTENT` (Privileged Intent)**).

```perl
my $result = $client->search_guild_messages($guild_id,
    content    => 'hello',
    channel_id => [ $channel_id ],
    author_id  => [ $user_id ],
    pinned     => 1,
    limit      => 25,
);

print $result->{total_results};
for my $group (@{ $result->{messages} || [] }) {
    for my $m (@$group) { print "$m->{id}\n" }
}
```

| Key | Description |
|---|---|
| `content` | Search term (up to 1024 chars) |
| `limit` / `offset` | 1–25 / 0–9975 |
| `max_id` / `min_id` | Message ID range |
| `channel_id` / `author_id` / `mentions` / `mentions_role_id` | Arrays of IDs (max 500 / 100) |
| `author_type` / `has` / `embed_type` / `embed_provider` / `link_hostname` | Arrays of strings |
| `replied_to_user_id` / `replied_to_message_id` | Arrays of IDs |
| `mention_everyone` / `pinned` / `include_nsfw` | Booleans |
| `sort_by` / `sort_order` | Ordering (`asc` / `desc`) |
| `slop` | Term slop (0–100) |

- Arrays are sent as `channel_id=1&channel_id=2`
- If the index is not built yet you get `{ code => 110000, retry_after => ... }`; wait a moment and retry
- The result is `{ messages => [[...]], total_results => n }` (`messages` is an array of groups)

## Related pages

- [Client](client.md)
- [Components](components.md)
- [Limits](limits.md)
