# Command builders

Build slash command / context menu definitions and validate them before
sending. Covers `Disperl::Commands`'s `command` / `option` and the diff-based
`sync_commands`.

## Table of contents

- [Basics](#basics)
- [Command types](#command-types)
- [Option types](#option-types)
- [Building options](#building-options)
- [What gets validated](#what-gets-validated)
- [Localizations](#localizations)
- [Permissions and contexts](#permissions-and-contexts)
- [Computing diffs](#computing-diffs)
- [Registering only the diff](#registering-only-the-diff)
- [Related pages](#related-pages)

## Basics

```perl
use Disperl::Commands qw(command option);

my $ping = command(
    name        => 'ping',
    description => 'replies pong',
);

my $echo = command(
    name        => 'echo',
    description => 'echoes the text',
    options     => [
        option(
            name        => 'text',
            description => 'text to echo',
            type        => 'string',
            required    => 1,
        ),
    ],
);
```

`name` can also be the first argument.

```perl
my $hello = command('hello', description => 'greets');
my $query = option('query', type => 'string', description => 'search term');
```

`command` / `option` return **new normalized hashes** (the input is not
modified). Booleans like `required` / `nsfw` are converted to `JSON::PP`
booleans, so the result can be sent with `JSON::PP` as-is.

## Command types

`type` is a name (case-insensitive, hyphens allowed) or a number. The default
is `CHAT_INPUT` (1).

| Name | Numeric | Meaning |
|---|---|---|
| `CHAT_INPUT` | 1 | Slash command |
| `USER` | 2 | User context menu |
| `MESSAGE` | 3 | Message context menu |
| `PRIMARY_ENTRY_POINT` | 4 | The app's primary entry command |

```perl
my $high_five = command(name => 'High Five', type => 'user');
my $bookmark  = command(name => 'Bookmark',  type => 'message');
```

`USER` / `MESSAGE` cannot have a `description`; it is silently removed if
given. `CHAT_INPUT` / `PRIMARY_ENTRY_POINT` require a `description`.

`command_type` converts between names and numbers.

```perl
use Disperl::Commands qw(command_type option_type);

command_type('user');         # 2
command_type(3);              # 3
option_type('SUB_COMMAND');   # 1
option_type('sub-command');   # 1 (hyphens normalize to underscores)
```

## Option types

| Name | Numeric | Meaning |
|---|---|---|
| `SUB_COMMAND` | 1 | Subcommand |
| `SUB_COMMAND_GROUP` | 2 | Subcommand group |
| `STRING` | 3 | String |
| `INTEGER` | 4 | Integer |
| `BOOLEAN` | 5 | Boolean |
| `USER` | 6 | User |
| `CHANNEL` | 7 | Channel |
| `ROLE` | 8 | Role |
| `MENTIONABLE` | 9 | User or role |
| `NUMBER` | 10 | Number |
| `ATTACHMENT` | 11 | Attachment |

## Building options

### choices

`STRING` / `INTEGER` / `NUMBER` accept `choices` (up to 25).

```perl
my $lang = option(
    name        => 'lang',
    description => 'language',
    type        => 'string',
    choices     => [
        { name => 'Perl', value => 'perl' },
        { name => 'Ruby', value => 'ruby', name_localizations => { ja => 'ルビー' } },
    ],
);
```

- String `value`s are 1–100 characters
- Integer `value`s must be integers
- `autocomplete` and `choices` cannot be combined

### Number ranges

`INTEGER` / `NUMBER` accept `min_value` / `max_value`. `min_value <=
max_value` is required.

```perl
option(
    name        => 'amount',
    description => 'how many',
    type        => 'integer',
    min_value   => 1,
    max_value   => 10,
);
```

### Channel types

`CHANNEL` accepts `channel_types` (values 0–16).

```perl
option(
    name          => 'target',
    description   => 'where to post',
    type          => 'channel',
    channel_types => [0, 5],    # text / announcement
);
```

### File types (ATTACHMENT)

`ATTACHMENT` accepts `file_types` (up to 10). Each value is a group name
(`image` / `video` / `audio`) or a dot-prefixed extension (e.g. `.pdf`).
Dot-prefixed extensions are normalized to lowercase, matching Discord.

```perl
option(
    name       => 'upload',
    description => 'attached file',
    type       => 'attachment',
    file_types => [ 'image', '.pdf' ],
);
```

> Only the extension is checked, not the file contents (a Discord-side
> behavior). Validate the received file on your side for dangerous types.

### Subcommands

`SUB_COMMAND` / `SUB_COMMAND_GROUP` hold children in `options`. When the
command's top-level `options` contain subcommands, **all** of them must be
subcommands (mixing with regular options is not allowed).

```perl
my $config = command(
    name        => 'config',
    description => 'settings',
    options     => [
        option(
            name        => 'admin',
            description => 'for admins',
            type        => 'sub_command_group',
            options     => [
                option(
                    name        => 'get',
                    description => 'get',
                    type        => 'sub_command',
                    options     => [
                        option('key', type => 'string', description => 'key'),
                    ],
                ),
            ],
        ),
        option(name => 'show', type => 'sub_command', description => 'show'),
    ],
);
```

On the router side, register them with spaces like `config admin get`. See
[Router](router.md).

## What gets validated

The following are validated before sending; violations `die`.

| Target | Condition |
|---|---|
| Command name | 1–32 chars. `CHAT_INPUT` must be lowercase alphanumerics, `-`, `_`, Unicode letters / digits (`USER` / `MESSAGE` are free) |
| Option name | 1–32 chars, lowercase alphanumerics, `-`, `_`, Unicode letters / digits |
| Description | 1–100 chars (not needed for `USER` / `MESSAGE`) |
| Top-level options | Max 25. No mixing subcommands with regular options |
| Subcommands | Cannot have `required` / `choices`, and cannot contain subcommands |
| Subcommand groups | Children must be `SUB_COMMAND` only; children are required |
| choices | Only `STRING` / `INTEGER` / `NUMBER`. Max 25 |
| autocomplete | Only `STRING` / `INTEGER` / `NUMBER`. Cannot combine with `choices` |
| min / max | Only `INTEGER` / `NUMBER`. `INTEGER` must be integral, within ±2^53 |
| channel_types | `CHANNEL` only. Values 0–16 |
| file_types | `ATTACHMENT` only. Up to 10 strings (group names / dot-prefixed extensions, lowercased) |
| integration_types | 0–1 (GUILD_INSTALL / USER_INSTALL) |
| contexts | 0–2 (server / DM / private channel) |

`normalize_command` / `normalize_option` return normalized hashes, and
`validate_command` only validates and returns `1`.

```perl
use Disperl::Commands qw(normalize_command validate_command);

my $payload = normalize_command({ name => 'ping', description => 'pong' });
validate_command($payload);    # 1 when fine, dies otherwise
```

## Localizations

Set `name_localizations` / `description_localizations` as locale name =>
string. `locale_map` lists the supported locales.

```perl
my $hello = command(
    name        => 'hello',
    description => 'Hello',
    name_localizations        => { ja => 'こんにちは' },
    description_localizations => { ja => 'あいさつ' },
);
```

- Command / option name localizations are up to 32 chars
- Description localizations are up to 100 chars
- Choice `name_localizations` are up to 100 chars
- Unknown locales `die`

## Permissions and contexts

```perl
my $admin = command(
    name                       => 'admin',
    description                => 'for admins',
    default_member_permissions => ['MANAGE_GUILD'],
    dm_permission              => 0,
    nsfw                       => 0,
    contexts                   => [0],       # guilds only
    integration_types          => [0],       # guild installs only
);
```

- `default_member_permissions` accepts an array of permission names, a bitmask
  number, or `undef`. Arrays are converted to a numeric string via
  `permission_bits`; `undef` removes the field
- `dm_permission` / `nsfw` / `default_permission` are converted to booleans
- `contexts` defaults to `[0, 1, 2]` and `integration_types` to `[0]` (Discord's defaults)

## Computing diffs

`diff_commands` compares local definitions with the current remote set.

```perl
use Disperl::Commands qw(diff_commands);

my $diff = diff_commands(\@local, $remote);

$diff->{create};      # new (local definitions)
$diff->{update};      # { local => ..., remote => ... }
$diff->{delete};      # only on the remote
$diff->{unchanged};   # unchanged
$diff->{skipped};     # kept when prune => 0
```

- Command identity is judged by `type` and `name`
- Only **fields present in the local definitions** are compared. Remote-only
  fields like `id` and defaults Discord filled in are ignored
- `prune` defaults to `1` (remote-only commands become delete targets).
  Passing `prune => 0` moves them to `skipped`

## Registering only the diff

`sync_commands` fetches the current registrations and applies only the diff.

```perl
my $result = $client->sync_commands($app_id, \@commands);

# sync guild commands (instant)
my $guild_result = $client->sync_commands(
    $app_id, \@commands,
    guild_id => $guild_id,
    prune    => 0,          # do not delete remote-only commands
);
```

The return value is this hash.

| Key | Content |
|---|---|
| `created` | Array of created commands |
| `updated` | Array of updated commands |
| `deleted` | Array of deleted commands |
| `unchanged` | Array of unchanged commands |
| `skipped` | Array kept by `prune => 0` |

- Returns `undef` if listing fails or any create / update / delete fails
  (details in `last_error`)
- Create uses `POST`, update `PATCH`, delete `DELETE`
- The bulk `register_global_commands` / `register_guild_commands` still use
  `PUT` and replace the whole array. Use `sync_commands` for diffs only

```sh
# also available from the CLI
perl test.pl commands --sync
perl test.pl commands --sync --keep --guild 123456789012345678
```

## Related pages

- [Interactions](interactions.md)
- [Router](router.md)
- [Limits](limits.md)
- [CLI](cli.md)
