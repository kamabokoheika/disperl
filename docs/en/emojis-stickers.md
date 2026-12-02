# Emojis / stickers / soundboard

Manages a guild's emojis, stickers, and soundboard sounds. Creating,
modifying, and deleting all require the corresponding permissions
(`MANAGE_GUILD_EXPRESSIONS` etc.).

## Table of contents

- [Emojis](#emojis)
- [Stickers](#stickers)
- [Soundboard](#soundboard)
- [Specifying images and audio](#specifying-images-and-audio)
- [Disperl::Sticker](#disperlsticker)
- [Related pages](#related-pages)

## Emojis

```perl
# list / fetch
my $emojis = $client->get_guild_emojis($guild_id);
my $emoji  = $client->get_guild_emoji($guild_id, $emoji_id);

# create (image is a file path or data URI)
my $created = $client->create_guild_emoji(
    $guild_id,
    name  => 'party',
    image => 'party.png',
    roles => [ $role_id ],       # everyone can use it when omitted
    reason => 'added',
);

# rename / restrict using roles
$client->update_guild_emoji($guild_id, $emoji_id, name => 'party2');
$client->update_guild_emoji($guild_id, $emoji_id, roles => []);    # lift the restriction

$client->delete_guild_emoji($guild_id, $emoji_id, reason => 'removed');
```

| Method | Returns | Description |
|---|---|---|
| `get_guild_emojis($guild_id)` | array | Emoji list |
| `get_guild_emoji($guild_id, $emoji_id)` | hash | Fetch one emoji |
| `create_guild_emoji($guild_id, %opts)` | hash | `name` / `image` / `roles` / `reason` |
| `update_guild_emoji($guild_id, $emoji_id, %opts)` | hash | `name` / `roles` / `reason` |
| `delete_guild_emoji($guild_id, $emoji_id, %opts)` | `1` | `reason` |

- `name` is 2–32 chars
- `image` is PNG / JPEG / GIF (up to 256KB)
- `roles` is an array; `[]` restores "everyone can use it"

## Stickers

```perl
# standard stickers / packs
my $sticker = $client->get_sticker($sticker_id);
my $packs   = $client->get_sticker_packs;        # { sticker_packs => [...] }
my $pack    = $client->get_sticker_pack($pack_id);

# guild stickers
my $stickers = $client->get_guild_stickers($guild_id);
my $one      = $client->get_guild_sticker($guild_id, $sticker_id);

my $created = $client->create_guild_sticker(
    $guild_id,
    name        => 'party',
    tags        => 'party,fun',      # search tags
    file        => 'party.png',      # or data => $bytes
    description => 'description',
);

$client->update_guild_sticker($guild_id, $sticker_id, name => 'party2', tags => 'party');
$client->delete_guild_sticker($guild_id, $sticker_id, reason => 'removed');
```

| Method | Returns | Description |
|---|---|---|
| `get_sticker($sticker_id)` | hash | A standard sticker |
| `get_sticker_packs()` | hash | Standard pack list (`sticker_packs`) |
| `get_sticker_pack($pack_id)` | hash | Fetch one pack |
| `get_guild_stickers($guild_id)` | array | The guild's stickers |
| `get_guild_sticker($guild_id, $sticker_id)` | hash | A guild sticker |
| `create_guild_sticker($guild_id, %opts)` | hash | `name` / `tags` / `file` or `data` / `description` / `filename` / `reason` |
| `update_guild_sticker($guild_id, $sticker_id, %opts)` | hash | `name` / `tags` / `description` / `reason` |
| `delete_guild_sticker($guild_id, $sticker_id, %opts)` | `1` | `reason` |

- `name` is 2–30 chars; `tags` is required
- Images are sent as **multipart/form-data** (PNG / APNG / GIF, up to 512KB)

## Soundboard

```perl
# default sounds / guild sounds
my $defaults = $client->get_default_soundboard_sounds;
my $sounds   = $client->get_guild_soundboard_sounds($guild_id);   # { items => [...] }
my $sound    = $client->get_guild_soundboard_sound($guild_id, $sound_id);

my $created = $client->create_guild_soundboard_sound(
    $guild_id,
    name       => 'fanfare',
    sound      => 'fanfare.mp3',      # mp3 / ogg (up to 512KB)
    volume     => 0.8,                # 0.0–1.0 (default 1)
    emoji_name => "\x{1F389}",
);

$client->update_guild_soundboard_sound($guild_id, $sound_id, name => 'fanfare2');
$client->update_guild_soundboard_sound($guild_id, $sound_id,
    emoji_name => undef, emoji_id => undef);    # remove the emoji

$client->delete_guild_soundboard_sound($guild_id, $sound_id, reason => 'removed');

# play while connected to a VC
$client->send_soundboard_sound($voice_channel_id, $sound_id);
$client->send_soundboard_sound($voice_channel_id, $sound_id, source_guild_id => $other_guild_id);
```

| Method | Returns | Description |
|---|---|---|
| `get_default_soundboard_sounds()` | array | Discord's default sounds |
| `get_guild_soundboard_sounds($guild_id)` | hash | `{ items => [...] }` |
| `get_guild_soundboard_sound($guild_id, $sound_id)` | hash | Fetch one sound |
| `create_guild_soundboard_sound($guild_id, %opts)` | hash | `name` / `sound` / `volume` / `emoji_id` / `emoji_name` / `reason` |
| `update_guild_soundboard_sound($guild_id, $sound_id, %opts)` | hash | Same as above |
| `delete_guild_soundboard_sound($guild_id, $sound_id, %opts)` | `1` | `reason` |
| `send_soundboard_sound($channel_id, $sound_id, %opts)` | `1` | Play while in a VC; `source_guild_id` selects other guilds' sounds |

- `name` is 1–32 chars; `volume` is 0–1
- `sound` is a JSON data URI (not multipart)
- Passing `undef` to `emoji_id` / `emoji_name` removes them (as shown above)

## Specifying images and audio

`image` / `sound` can be given as either of:

1. A path to an existing file (Content-Type guessed from the extension, converted to a data URI)
2. A data URI like `data:image/png;base64,...` (sent as-is)

```perl
$client->create_guild_emoji($guild_id, name => 'party', image => 'party.png');
$client->create_guild_emoji($guild_id, name => 'party',
    image => 'data:image/png;base64,iVBORw0KGgo=');
```

Only stickers use multipart, so use `file => $path` or
`data => $bytes, filename => 'party.png'`.

## Disperl::Sticker

Converts sticker types and image formats between names and numbers.

```perl
use Disperl::Sticker qw(
    sticker_type_map sticker_type_name sticker_type_value
    sticker_format_map sticker_format_name sticker_format_value
);

sticker_type_value('guild');     # 2
sticker_type_name(1);            # STANDARD
sticker_format_value('lottie');  # 3
sticker_format_name(4);          # GIF
```

| Type | Value | Image format | Value |
|---|---|---|---|
| `STANDARD` | 1 | `PNG` | 1 |
| `GUILD` | 2 | `APNG` | 2 |
| | | `LOTTIE` | 3 |
| | | `GIF` | 4 |

## Related pages

- [Client](client.md)
- [Messages](messages.md)
- [Limits](limits.md)
- [CLI](cli.md)
