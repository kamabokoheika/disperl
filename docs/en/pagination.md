# Pagination

Discord's list APIs cap how much they return per call. The `each_*` methods
walk every item, advancing the cursor automatically.

## Table of contents

- [Usage](#usage)
- [Message history](#message-history)
- [Members](#members)
- [Bans](#bans)
- [Audit log](#audit-log)
- [Shared options](#shared-options)
- [Related pages](#related-pages)

## Usage

```perl
my $count = $client->each_message($channel_id, sub {
    my ($message) = @_;
    print "$message->{id} $message->{content}\n";
});
print "$count items\n";
```

- The callback is called once per item
- Returning a **false value stops it on the spot** (when you only need a prefix)
- The return value is the number processed. `undef` on API errors (see `last_error`)

## Message history

```perl
# walks toward older messages (processing newest first)
$client->each_message($channel_id,
    before => $message_id,    # start before this message
    limit  => 100,            # page size (1–100, default 100)
    max    => 1000,           # overall cap (optional)
    sub {
        my ($message) = @_;
        return 0 if $message->{author}{bot};   # stop at the first bot message
    },
);
```

| Option | Description |
|---|---|
| `before` | Start position (walks older than this message) |
| `limit` | Page size (1–100, default 100) |
| `max` | Overall cap to process |
| `callback` | Called once per item |

## Members

Requires `GUILD_MEMBERS` (Privileged Intent). Walks user IDs in ascending order.

```perl
$client->each_guild_member($guild_id,
    limit => 1000,
    sub {
        my ($member) = @_;
        print "$member->{user}{id}\n";
    },
);
```

| Option | Description |
|---|---|
| `after` | Start position (after this user) |
| `limit` | Page size (1–1000, default 1000) |
| `max` | Overall cap to process |

## Bans

```perl
$client->each_guild_ban($guild_id, limit => 1000, sub {
    my ($ban) = @_;
    print "$ban->{user}{id}: $ban->{reason}\n";
});
```

## Audit log

Filter options pass straight through.

```perl
$client->each_audit_log_entry($guild_id,
    action_type => 'MEMBER_KICK',
    limit       => 100,
    sub {
        my ($entry) = @_;
        print "$entry->{id}\n";
    },
);
```

| Option | Description |
|---|---|
| `action_type` / `user_id` / `before` / `after` | Same as `get_guild_audit_log` |
| `limit` | Page size (1–100, default 100) |

## Shared options

| Option | Description |
|---|---|
| `callback` | Required. You may put `sub {...}` directly at the end |
| `max` | Overall cap to process (stops when reached) |
| `limit` | Page size (caps differ per method) |

- An API error mid-way returns `undef` (work done so far is kept)
- If the cursor stops advancing it stops to avoid an infinite loop
- `callback => sub {...}` and a trailing `sub {...}` are both fine

## Related pages

- [Client](client.md)
- [Messages](messages.md)
- [Members](members.md)
- [Audit log](audit-log.md)
