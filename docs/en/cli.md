# CLI

`test.pl` is a ready-to-use verification CLI.

## Table of contents

- [Basics](#basics)
- [Message operations](#message-operations)
- [Polls](#polls)
- [Threads](#threads)
- [Forums](#forums)
- [Channel management](#channel-management)
- [Smaller APIs](#smaller-apis)
- [Guild settings / monetization](#guild-settings--monetization)
- [Other management APIs](#other-management-apis)
- [Role management](#role-management)
- [Member management](#member-management)
- [Audit log](#audit-log)
- [AutoMod](#automod)
- [Scheduled events](#scheduled-events)
- [Guild / webhooks](#guild--webhooks)
- [Command registration](#command-registration)
- [HTTP interactions](#http-interactions)
- [watch](#watch)
- [Output and argument encoding](#output-and-argument-encoding)
- [Related pages](#related-pages)

## Basics

```sh
perl test.pl help                  # help (all commands)
perl test.pl help commands         # category list
perl test.pl help poll             # filter by category
perl test.pl check                 # token / gateway / channel / guild / permissions
perl test.pl version               # compare the current version with the latest GitHub release
perl test.pl send "Hello"          # send (reads stdin when no argument)
perl test.pl embed                 # send an embed
perl test.pl history 20            # show history (default 10 / max 100)
perl test.pl typing                # show "typing..."
```

- `send` reads stdin (UTF-8) when there is no argument
- The result prints the message ID, which you can pass to `edit` / `react` / `delete`
- `check` verifies the token, gateway (remaining session starts), channel,
  guild, and effective channel permissions at once
  - In DMs / group DMs it skips the guild checks
  - If permissions required to send (`VIEW_CHANNEL` / `SEND_MESSAGES` /
    `EMBED_LINKS` / `ATTACH_FILES` / `READ_MESSAGE_HISTORY`) are missing, it exits with code 1

```sh
Get-Content memo.txt -Raw | perl test.pl send
```

## Message operations

```sh
perl test.pl edit <ID> "new body"
perl test.pl delete <ID>
perl test.pl react <ID> check      # check / thumbsup / wave / heart / tada / fire / eyes
perl test.pl reactions <ID> check  # users who reacted
perl test.pl pin <ID>
perl test.pl unpin <ID>
perl test.pl pins
perl test.pl purge <ID> <ID> ...   # bulk delete 2–100 messages
perl test.pl upload <file> "body"
perl test.pl upload a.txt b.png "2 files"   # multiple attachments (up to 10)
perl test.pl dm <user-id> "body"
```

Emoji accept names as well as raw emoji (`✅` etc.).

## Polls

```sh
perl test.pl poll "Which one?" --answer cats --answer dogs --duration 24
perl test.pl poll "multi choice" --answer A --answer B --multiselect
perl test.pl poll-buttons "yes / no"          # classic button poll
perl test.pl poll-end <message-id>            # end and show results
perl test.pl poll-voters <message-id> <answer_id> --limit 100
```

## Threads

```sh
perl test.pl thread --private "consult"  # create a thread
perl test.pl threads                  # active threads (current guild)
perl test.pl threads --archived       # archived (current channel)
perl test.pl threads --archived --private
perl test.pl thread-join <ID>
perl test.pl thread-leave <ID>
perl test.pl thread-archive <ID>      # --unarchive / --lock / --unlock
perl test.pl thread-members <ID>
perl test.pl thread-delete <ID>
```

## Forums

Create posts (threads) in forum / media channels.

```sh
perl test.pl forum-tags <forum-id>            # tag list (IDs and names)
perl test.pl forum-post <title> "body"        # basic
perl test.pl forum-post "intro" "hi there" --tag-name "introductions"
perl test.pl forum-post "screenshot" --file shot.png --tag 111111111111111111
perl test.pl forum-post "consult" "body" --channel <forum-id> --reason "new post"
```

| Option | Description |
|---|---|
| `--tag <ID>` | Tag ID to apply (repeatable, up to 5) |
| `--tag-name <name>` | Resolve a tag by name and apply (repeatable) |
| `--file <path>` | Attachment (repeatable, up to 10) |
| `--channel <ID>` | Destination; defaults to the `.env` channel |
| `--reason <reason>` | Audit log reason |

- Omitting the body and using only `--file` also posts (for media channels)
- Posts are threads, so afterwards `DISCORD_CHANNEL_ID=<post-id>` lets you `send` into it

## Channel management

```sh
perl test.pl channel-create "chat"                       # text channel
perl test.pl channel-create "announcements" --type announcement --topic "news"
perl test.pl channel-create "voice" --type voice --parent <category-id>
perl test.pl channel-edit <ID> --name "new name"
perl test.pl channel-edit <ID> --topic "new topic" --slowmode 10
perl test.pl channel-edit <ID> --parent none              # remove from the category
perl test.pl channel-edit <ID> --nsfw 1
perl test.pl channel-move <ID> 3 --parent <category-id>
perl test.pl channel-delete <ID> --reason "unused"
perl test.pl channel-invites [ID]
```

| Command | Description |
|---|---|
| `channel-create <name>` | `--type` / `--parent` / `--topic` / `--slowmode` / `--guild` / `--reason` |
| `channel-edit <ID>` | `--name` / `--topic` / `--parent` / `--slowmode` / `--nsfw` / `--reason` |
| `channel-move <ID> <position>` | `--parent` / `--guild` |
| `channel-delete <ID>` | `--reason` (**cannot be undone**) |
| `channel-invites [ID]` | defaults to the `.env` channel |

`--type` is `text` / `voice` / `category` / `announcement` / `stage` / `forum` / `media`.
Without `--guild`, the guild of the `.env` channel is used.

### Permission overwrites

```sh
perl test.pl channel-perms <channel-id> <role-id> --deny VIEW_CHANNEL
perl test.pl channel-perms <channel-id> <role-id> \
    --allow VIEW_CHANNEL,SEND_MESSAGES --deny MANAGE_MESSAGES
perl test.pl channel-perms <channel-id> <user-id> --member --allow VIEW_CHANNEL
perl test.pl channel-perm-delete <channel-id> <role-id>
```

- Targets a role by default; `--member` targets a member (user)
- `--allow` / `--deny` are repeatable (`--allow A --allow B`)
- The omitted side is sent as `0` (existing grants are cleared)

```sh
perl test.pl permissions VIEW_CHANNEL SEND_MESSAGES   # => 3072 (3072)
perl test.pl permissions --names 3072                 # => VIEW_CHANNEL / SEND_MESSAGES
perl test.pl permissions                              # all 53 names
```

## Smaller APIs

### Messages

```sh
perl test.pl crosspost <message-id> [--channel ID]
```

### Emojis, stickers, soundboard

```sh
perl test.pl emojis [--guild ID]
perl test.pl emoji-create party party.png [--roles ID,ID] [--reason reason]
perl test.pl emoji-edit <ID> --name new [--roles ID,ID|none]
perl test.pl emoji-delete <ID> --reason reason

perl test.pl stickers [--guild ID]
perl test.pl sticker-packs
perl test.pl sticker-create party party.png --tags party
perl test.pl sticker-edit <ID> --name new [--tags party]
perl test.pl sticker-delete <ID>

perl test.pl sounds [--guild ID]
perl test.pl sound-create fanfare fanfare.mp3 --volume 0.8 [--emoji 🎉]
perl test.pl sound-edit <ID> [--name new] [--volume 0.5] [--emoji none]
perl test.pl sound-delete <ID>
```

### Stage

```sh
perl test.pl stage [--channel ID]
perl test.pl stage-create "showcase" --privacy guild_only --notify
perl test.pl stage-edit --topic "showcase (extended)" [--privacy public]
perl test.pl stage-delete [--channel ID]
```

### App info, command permissions, widget

```sh
perl test.pl application
perl test.pl command-perms [--guild ID]
perl test.pl command-perm <command-id>
perl test.pl command-perm-edit <command-id> \
    --allow-role <role-id> --deny-user <user-id> --allow-channel <channel-id>
perl test.pl widget [--guild ID]
perl test.pl widget-edit --enable --channel <channel-id>
perl test.pl preview [--guild ID]
perl test.pl vanity [--guild ID]
```

Without `--guild`, the guild of the current channel is used.

## Guild settings / monetization

### Guild settings

```sh
perl test.pl guild-edit --name "new name"
perl test.pl guild-edit --verification high --notifications only_mentions
perl test.pl guild-edit --system-flags suppress_join_notifications
perl test.pl guild-edit --afk-timeout 300 --premium-bar 1

perl test.pl welcome [--guild ID]
perl test.pl welcome-edit --enable --description "welcome" --welcome-channel <channel-id>
perl test.pl onboarding [--guild ID]
perl test.pl onboarding-edit --enable --mode onboarding_advanced \
    --default-channel <channel-id> --prompts prompts.json
```

- `--system-flags` takes `NAME,NAME` or `none`
- `--prompts` is a JSON file with the prompts array (see [Guild settings](guild-settings.md#onboarding))

### Follow / profile

```sh
perl test.pl follow <announcement-channel-id> <webhook-channel-id>
perl test.pl me
perl test.pl me-edit --username disperl
perl test.pl me-edit --avatar icon.png
perl test.pl me-edit --avatar none        # remove the icon
```

### App emojis / monetization

```sh
perl test.pl app-emojis
perl test.pl app-emoji-create party party.png
perl test.pl app-emoji-edit <ID> --name new
perl test.pl app-emoji-delete <ID>

perl test.pl entitlements --exclude-ended [--user ID] [--sku ID,ID]
perl test.pl entitlement <ID>
perl test.pl entitlement-consume <ID>
perl test.pl entitlement-test-create <SKU_ID> --owner <user/guild-id> --owner-type user_subscription
perl test.pl entitlement-test-delete <ID>
perl test.pl skus
perl test.pl sku-subscriptions <SKU_ID> [--user ID]

perl test.pl role-connections
perl test.pl role-connection-edit metadata.json
```

## Other management APIs

### Voice / interactions

```sh
perl test.pl voice-status [--channel ID]
perl test.pl voice-status-set "in a meeting" [--channel ID]
perl test.pl voice-status-clear [--channel ID]

perl test.pl original <interaction-token>          # show the original response
perl test.pl original-delete <interaction-token>   # delete the original response
```

### Guild admin / membership

```sh
perl test.pl bulk-ban <ID> <ID> ... [--delete-seconds N] [--guild ID] [--reason reason]
perl test.pl sticker-pack <ID>
perl test.pl regions [--guild ID]
perl test.pl my-guilds [--limit N] [--with-counts]
perl test.pl my-member [--guild ID]
perl test.pl leave-guild [--guild ID]

perl test.pl verification [--guild ID]
perl test.pl verification-edit --enable --description "agree to the rules"
perl test.pl verification-edit --fields fields.json

perl test.pl integrations [--guild ID]
perl test.pl integration-edit <ID> --expire-behavior kick --expire-grace-days 7
perl test.pl integration-edit <ID> --emoticons 0
perl test.pl integration-delete <ID> --reason "revoked"

perl test.pl templates [--guild ID]
perl test.pl template <code>
perl test.pl template-create "template" --description "description"
perl test.pl template-sync <code>
perl test.pl template-edit <code> --name "renamed"
perl test.pl template-delete <code>

perl test.pl sticker-send <sticker-id> ...
perl test.pl app-edit --description "description" --tags bot,utility --icon icon.png
perl test.pl voice-regions
perl test.pl poll "question" --answer A --answer B --layout default
```

### Permission math, commands, voice

```sh
perl test.pl perms-member <user-id> [--channel ID] [--guild ID] [--implicit 0|1]
perl test.pl perms-role <role-id> --channel ID [--implicit 0|1]
perl test.pl command-info <command-id> [--guild ID | --global]
perl test.pl voice-state [user-id|me] [--guild ID]
perl test.pl voice-state-edit [user-id|me] [--channel ID] [--suppress 0|1] [--speak-at ISO8601]
```

### Invite target users

```sh
perl test.pl invite --max-age 3600 --target-user <user-id> --role <role-id>
perl test.pl target-users <invite-code>              # prints CSV
perl test.pl target-user-add <invite-code> <user-id>
perl test.pl target-user-remove <invite-code> <user-id>
perl test.pl target-users-set <invite-code> users.csv
perl test.pl target-users-bulk-add <invite-code> <ID,ID>
perl test.pl target-users-bulk-delete <invite-code> <ID,ID>
perl test.pl target-users-job <invite-code>
```

- `target-users-set` is async; check completion with `target-users-job`

### Commands, search, guild admin

```sh
perl test.pl command-create <name> --description desc [--type N] [--guild ID | --global]
perl test.pl command-edit <ID> [--name name] [--description desc] [--guild ID | --global]
perl test.pl messages-search "hello" [--channel ID,ID] [--author ID,ID]
perl test.pl incident --invites-until 2026-12-01T20:00:00Z
perl test.pl incident --invites-until none --dms-until none
perl test.pl role-counts [--guild ID]
perl test.pl subscription <SKU_ID> <subscription-id>
perl test.pl sound-play <sound-id> [--source-guild ID] [--channel ID]
perl test.pl slack-webhook <ID> <token> "notification" [--username name]
perl test.pl github-webhook <ID> <token> payload.json
```

- `messages-search` requires `MESSAGE_CONTENT` (Privileged Intent)
- `pins` uses the new pins API (supports `--limit` / `--before`)

### OAuth2 / group DM

```sh
perl test.pl oauth-token <client-id> <secret> [--scope S]
perl test.pl oauth2-url <client-id> --redirect-uri URL --scope identify [--scope guilds]
perl test.pl oauth2-code <code> --client-id ID --redirect-uri URL --code-verifier V
perl test.pl oauth2-refresh <refresh-token> --client-id ID [--client-secret S]
perl test.pl oauth2-revoke <token> --client-id ID [--token-type-hint access_token|refresh_token]
perl test.pl oauth-me --bearer <access-token>
perl test.pl connections --bearer <access-token>
perl test.pl group-dm-add <channel-id> <user-id> <access-token> [--nick name]
perl test.pl group-dm-remove <channel-id> <user-id>
perl test.pl member-add <user-id> --token <access-token> [--nick name] [--roles ID,ID]
perl test.pl activity-instance <instance-id>
perl test.pl member-nick [name|none]
```

- `oauth2-url` prints the authorize URL plus the generated `state` /
  `code_verifier` (`--no-pkce` disables PKCE; `--state` pins it)
- Pass the value `oauth2-url` printed to `oauth2-code`'s `--code-verifier`
- Give `oauth2-code` a bearer token obtained through a proper OAuth2 flow (see [OAuth2](oauth2.md))
- `member-nick` changes only your own nickname

### Gateway capabilities

```sh
perl test.pl watch --capabilities CHANNEL_OBFUSCATION
```

- `verification-edit --fields` is a JSON array of the screening form (see
  [Guild admin](guild-admin.md#member-screening))

## Role management

```sh
perl test.pl roles                        # list (current guild)
perl test.pl roles --guild <guild-id>
perl test.pl role <role-id>              # details
perl test.pl role-create "moderator" \
    --permissions VIEW_CHANNEL,MANAGE_MESSAGES --color "#5865F2" --hoist --mentionable
perl test.pl role-edit <role-id> --name "new name"
perl test.pl role-edit <role-id> --permissions VIEW_CHANNEL,SEND_MESSAGES
perl test.pl role-edit <role-id> --no-hoist --mentionable
perl test.pl role-edit <role-id> --icon icon.png
perl test.pl role-edit <role-id> --icon none          # remove the icon
perl test.pl role-edit <role-id> --emoji 🔧
perl test.pl role-move <role-id> 5
perl test.pl role-delete <role-id> --reason "unused"
```

| Command | Description |
|---|---|
| `roles` | `--guild` |
| `role <ID>` | `--guild` |
| `role-create <name>` | `--permissions` / `--color` / `--hoist` / `--mentionable` / `--icon` / `--emoji` / `--guild` / `--reason` |
| `role-edit <ID>` | `--name` / `--permissions` / `--color` / `--hoist` / `--no-hoist` / `--mentionable` / `--no-mentionable` / `--icon` / `--emoji` / `--guild` / `--reason` |
| `role-move <ID> <position>` | `--guild` / `--reason` |
| `role-delete <ID>` | `--guild` / `--reason` (**cannot be undone**) |

- `--permissions` accepts both comma lists and repetition
- `--color` is `#RRGGBB` / `0xRRGGBB` / an integer
- `--icon` is PNG / JPG / GIF / WebP; `none` removes it
- `--emoji none` removes a Unicode emoji

## Member management

```sh
perl test.pl members                      # list (current guild)
perl test.pl members --limit 100 --after <user-id>
perl test.pl member <user-id>
perl test.pl member-search kama --limit 10

perl test.pl member-edit <user-id> --nick "new name"
perl test.pl member-edit <user-id> --nick none            # restore the nickname
perl test.pl member-edit <user-id> --roles <role-id>,<role-id>
perl test.pl member-edit <user-id> --roles none           # remove all roles
perl test.pl member-edit <user-id> --mute 1 --deaf 1
perl test.pl member-edit <user-id> --channel none          # disconnect from voice
perl test.pl member-edit <user-id> --timeout 2026-12-01T20:00:00Z
perl test.pl member-edit <user-id> --timeout none          # clear the timeout

perl test.pl member-role-add <user-id> <role-id>
perl test.pl member-role-remove <user-id> <role-id>
perl test.pl kick <user-id> --reason "rules violation"
perl test.pl ban <user-id> --delete-seconds 86400 --reason "spam"
perl test.pl unban <user-id> --reason "cleared"
perl test.pl bans --limit 100
perl test.pl prune --days 7                    # counts the targets only
perl test.pl prune --days 7 --compute --reason "regular cleanup"
perl test.pl member-perms <user-id>
perl test.pl member-perms <user-id> --channel <channel-id>
```

| Command | Description |
|---|---|
| `members` | `--guild` / `--limit` / `--after` |
| `member <ID>` | `--guild` |
| `member-search <query>` | `--guild` / `--limit` |
| `member-edit <ID>` | `--nick` / `--roles` / `--mute` / `--deaf` / `--channel` / `--timeout` / `--guild` / `--reason` |
| `member-role-add <user-id> <role-id>` | `--guild` / `--reason` |
| `member-role-remove <user-id> <role-id>` | `--guild` / `--reason` |
| `kick <ID>` | `--guild` / `--reason` (**cannot be undone**) |
| `ban <ID>` | `--delete-seconds` / `--guild` / `--reason` (**cannot be undone**) |
| `unban <ID>` | `--guild` / `--reason` |
| `bans` | `--guild` / `--limit` / `--before` / `--after` |
| `prune` | `--days` / `--include-role` / `--compute` / `--guild` / `--reason` |
| `member-perms <ID>` | `--channel` / `--guild` |

- List commands like `members` need `GUILD_MEMBERS` (Privileged Intent)
- `--roles` / `--timeout` / `--nick` / `--channel` clear with `none`
- `prune` only **counts the targets** by default; add `--compute` to execute
- `--delete-seconds` is 0–604800 (default 0 = keep messages)

## Audit log

```sh
perl test.pl audit-log                          # latest 50
perl test.pl audit-log --limit 20
perl test.pl audit-log --action MEMBER_KICK
perl test.pl audit-log --action 25              # numbers work too
perl test.pl audit-log --user <user-id>
perl test.pl audit-log --before <entry-id>
perl test.pl audit-log --after 0                # from the oldest
perl test.pl audit-log --actions                # list of event types
perl test.pl audit-log --guild <guild-id>
```

| Option | Description |
|---|---|
| `--guild <ID>` | Target guild (defaults to the `.env` channel's guild) |
| `--user <ID>` | Filter by the executor |
| `--action <type>` | Event type (name / number) |
| `--before <ID>` / `--after <ID>` | Paging |
| `--limit <N>` | 1–100 (default 50) |
| `--actions` | Print the event types (no API call) |

- Requires the `VIEW_AUDIT_LOG` permission
- `--before` is newest-first, `--after` oldest-first
- `--actions` uses no network and prints all 71 kinds

## AutoMod

```sh
perl test.pl automod                           # rule list
perl test.pl automod-rule <ID>                 # details

# keywords (block + alert)
perl test.pl automod-create "anti-spam" --trigger KEYWORD \
    --keyword spam --keyword crypto --regex "https?://" \
    --allow example.com --block --custom-message "no ads" \
    --alert-channel <channel-id>

# mention limit (up to 5, then a 600-second timeout)
perl test.pl automod-create "mention limit" --trigger MENTION_SPAM \
    --mention-limit 5 --timeout 600 --block

# built-in word sets
perl test.pl automod-create "bad words" --trigger KEYWORD_PRESET \
    --preset PROFANITY --preset SLURS --block-interaction

perl test.pl automod-edit <ID> --disable
perl test.pl automod-edit <ID> --enable
perl test.pl automod-edit <ID> --name "new name"
perl test.pl automod-edit <ID> --trigger KEYWORD --keyword update --block
perl test.pl automod-delete <ID> --reason "unused"
```

| Option | Description |
|---|---|
| `--guild <ID>` | Target guild (defaults to the `.env` channel's guild) |
| `--trigger <type>` | Trigger type (required for `automod-create`) |
| `--event <type>` | Event type (default `MESSAGE_SEND`) |
| `--keyword` / `--regex` / `--preset` / `--allow` | `trigger_metadata` (repeatable) |
| `--mention-limit <N>` / `--raid-protection` | For `MENTION_SPAM` |
| `--block` / `--custom-message <text>` | Block the message |
| `--alert-channel <ID>` | Alert channel |
| `--timeout <seconds>` | Timeout |
| `--block-interaction` | Block interactions |
| `--exempt-role` / `--exempt-channel` | Exempt roles / channels (repeatable) |
| `--disabled` | Create disabled (enabled by default) |
| `--enable` / `--disable` | Enable / disable on edit |
| `--reason <reason>` | Audit log reason |

- Requires the `MANAGE_GUILD` permission (`--timeout` also needs `MODERATE_MEMBERS`)
- `automod-create` creates enabled (`enabled => 1`) by default
- Pass `--custom-message` together with `--block`
- Specifying `--block` etc. on `automod-edit` replaces `actions`

## Scheduled events

```sh
perl test.pl events                       # list (current guild)
perl test.pl events --users               # with attendee counts
perl test.pl event <event-id>
perl test.pl event-users <event-id> --with-member

# external events (--end and --location are required)
perl test.pl event-create "regular meeting" --start 2026-12-01T20:00:00Z \
    --end 2026-12-01T22:00:00Z --location "Discord"

# voice / stage events (--channel required)
perl test.pl event-create "workshop" --type voice --channel <voice-id> \
    --start 2026-12-01T20:00:00Z

perl test.pl event-edit <event-id> --name "new name"
perl test.pl event-edit <event-id> --status active    # start
perl test.pl event-edit <event-id> --status completed # end
perl test.pl event-delete <event-id> --reason "canceled"
```

| Command | Description |
|---|---|
| `events` | `--guild` / `--users` |
| `event <ID>` | `--guild` / `--users` |
| `event-create <name>` | `--start` (required) / `--end` / `--type` / `--channel` / `--location` / `--description` / `--guild` / `--reason` |
| `event-edit <ID>` | `--name` / `--description` / `--start` / `--end` / `--location` / `--status` / `--guild` / `--reason` |
| `event-delete <ID>` | `--guild` / `--reason` |
| `event-users <ID>` | `--limit` / `--with-member` / `--guild` |

- `--type` is `external` (default) / `voice` / `stage`
- `--status` is `scheduled` / `active` / `completed` / `canceled`
- Times are ISO8601 (`2026-12-01T20:00:00Z` / `+09:00` allowed)
- `--description ""` clears the description

## Guild / webhooks

```sh
perl test.pl channels              # channel list (current guild)
perl test.pl channels <guild-id>    # specify a guild
perl test.pl invite                # an invite link (24 hours)
perl test.pl user <user-id>      # user info
perl test.pl webhook <ID> <token> "body"

# webhook management
perl test.pl webhook-create "notifier" --avatar icon.png
perl test.pl webhook-create "notifier" --channel <channel-id> --reason "for testing"
perl test.pl webhooks              # list for the current channel
perl test.pl webhooks --guild <guild-id>
perl test.pl webhook-info <ID>
perl test.pl webhook-info <ID> --token <token>
perl test.pl webhook-edit <ID> --name "new name"
perl test.pl webhook-edit <ID> --avatar icon.png
perl test.pl webhook-delete <ID>

# messages sent by a webhook
perl test.pl webhook-message <ID> <token> <message-id>
perl test.pl webhook-message-edit <ID> <token> <message-id> "new body"
perl test.pl webhook-message-edit <ID> <token> <message-id> --file memo.txt
perl test.pl webhook-message-delete <ID> <token> <message-id>
```

- `--avatar` supports png / jpg / gif / webp (converted to a data URI)
- `--thread` targets webhook messages inside a thread

## Command registration

```sh
perl test.pl commands              # registers /ping /echo /poll /form into the guild
perl test.pl commands --list       # list registered commands
perl test.pl commands --sync       # apply only the diff (create / update / delete)
perl test.pl commands --sync --keep  # no deletes, only creates / updates
perl test.pl commands --global     # register globally (up to 1 hour to propagate)
```

| Option | Description |
|---|---|
| `--list` | Only list, no registration |
| `--sync` | Compare with the remote and apply only the diff |
| `--keep` | With `--sync`, do not delete remote-only commands |
| `--global` | Register globally (defaults to the current guild) |
| `--guild <ID>` / `--guild=<ID>` | Target guild |

> Normal registration is a `PUT` (full replacement). Existing guild commands
> disappear. Use `--sync` when you do not want that; see [Command builders](commands.md).

## HTTP interactions

Runs a local server for the Interactions Endpoint URL (see
[HTTP interactions](http-interactions.md)).

```sh
perl test.pl http-interactions <public-key> [--port 8080] [--host 127.0.0.1]
```

| Item | Description |
|---|---|
| `<public-key>` | The Developer Portal's Public Key; defaults to `DISCORD_PUBLIC_KEY` |
| `--port` | Listen port (default 8080) |
| `--host` | Listen address (default 127.0.0.1) |

- Automatically answers PING (type 1) — the endpoint registration health check
- With `DISCORD_TOKEN` set, answers a `/ping` command over REST
- Prepare a public URL with a tunnel etc. (see the page body)

## watch

Connects to the Gateway and watches events.

```sh
perl test.pl watch
perl test.pl watch --status idle --activity "standing by"
perl test.pl watch --status invisible   # appears offline
perl test.pl watch --shard 0/2          # sharding
```

| Option | Description |
|---|---|
| `--status <state>` | `online` / `idle` / `dnd` / `invisible` / `offline` |
| `--activity <name>` | Activity display name |
| `--type <kind>` | `playing` / `streaming` / `listening` / `watching` / `competing` / `custom` |
| `--shard <ID/COUNT>` | Shard (e.g. `0/2`) |
| `--capabilities NAME,NAME` | Gateway capabilities (e.g. `CHANNEL_OBFUSCATION`) |

What responds during `watch`:

- Message commands: `!ping` / `!echo` / `!poll` / `!status` / `!activity` / `!help`
- Buttons (the `!poll` vote)
- Slash commands: `/ping` / `/echo` / `/poll` / `/form`
- `/poll` suggestions (autocomplete)
- `/form` modal submits

`!status idle` and `!activity "working"` also change the presence.
Presence lasts only while connected (exiting returns to plain offline).

> `!poll` reacts only to messages from **other users** (the bot ignores its own).

## Output and argument encoding

Windows consoles are often cp932, so output matches the actual code page.

| Env var | Default | Description |
|---|---|---|
| `DISPERL_CONSOLE_ENCODING` | actual code page | Output encoding; `UTF-8` also allowed |
| `DISPERL_ARG_ENCODING` | `cp932` | Command-line argument encoding |

```sh
set DISPERL_CONSOLE_ENCODING=UTF-8
perl test.pl history
```

## Related pages

- [Client](client.md)
- [HTTP interactions](http-interactions.md)
- [Gateway](gateway.md)
- [Channel management](channels.md)
- [Forums / media](forums.md)
- [Emojis / stickers / soundboard](emojis-stickers.md)
- [Stage instances](stage.md)
- [Applications](applications.md)
- [Guild settings](guild-settings.md)
- [Guild admin](guild-admin.md)
- [Entitlements / SKU](entitlements.md)
- [Role connections](role-connections.md)
- [OAuth2](oauth2.md)
- [Scheduled events](events.md)
- [Troubleshooting](troubleshooting.md)
