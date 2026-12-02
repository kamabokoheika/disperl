# Scheduled events

Creates, modifies, and deletes a guild's scheduled events (voice / stage /
external events).

## Table of contents

- [Listing and fetching](#listing-and-fetching)
- [Creation](#creation)
- [Modifying](#modifying)
- [Deletion](#deletion)
- [Attendees](#attendees)
- [Rules](#rules)
- [Related pages](#related-pages)

## Listing and fetching

```perl
my $events = $client->get_scheduled_events($guild_id);
my $event  = $client->get_scheduled_event($guild_id, $event_id);

# include the attendee count
my $with_count = $client->get_scheduled_events($guild_id, with_user_count => 1);
```

| Method | Returns |
|---|---|
| `get_scheduled_events($guild_id, %opts)` | Array of events |
| `get_scheduled_event($guild_id, $event_id, %opts)` | One event |

With `with_user_count => 1`, `user_count` is included.

## Creation

### External events

With `entity_type => 'external'`, `scheduled_end_time` and `location` are
required.

```perl
my $event = $client->create_scheduled_event(
    $guild_id,
    name                 => 'regular meeting',
    description          => 'monthly progress sharing',
    entity_type          => 'external',
    scheduled_start_time => '2026-12-01T20:00:00Z',
    scheduled_end_time   => '2026-12-01T22:00:00Z',
    location             => 'a Discord voice channel',
);
```

### Voice / stage events

`channel_id` is required. `entity_metadata` is not needed (ignored if sent).

```perl
$client->create_scheduled_event(
    $guild_id,
    name                 => 'workshop',
    entity_type          => 'voice',          # stage also works
    channel_id           => $voice_channel_id,
    scheduled_start_time => '2026-12-01T20:00:00Z',
);
```

### Options

| Key | Description |
|---|---|
| `name` | (required) 1–100 chars |
| `entity_type` | (required) `stage` (1) / `voice` (2) / `external` (3) |
| `scheduled_start_time` | (required) ISO8601 |
| `scheduled_end_time` | Required for external events. ISO8601 |
| `description` | Up to 1,000 chars |
| `location` | Shorthand for `entity_metadata => { location => ... }`; required for external events (1–100 chars) |
| `channel_id` | Required for voice / stage; not allowed for external |
| `privacy_level` | Only `2` (GUILD_ONLY). Default 2 |
| `image` | Cover image (`data:image/png;base64,...`) |
| `recurrence_rule` | Recurrence rule (hash) |
| `reason` | Audit log reason |

ISO8601 formats:

```
2026-12-01T20:00:00Z
2026-12-01T20:00:00+09:00
2026-12-01 20:00:00Z        # a space separator also works
```

- An end time before or at the start time `die`s before sending
- Timezone-aware comparisons are done correctly

## Modifying

```perl
$client->update_scheduled_event($guild_id, $event_id, name => 'new name');
$client->update_scheduled_event($guild_id, $event_id, status => 'active');
$client->update_scheduled_event($guild_id, $event_id, status => 'completed');
$client->update_scheduled_event($guild_id, $event_id, status => 'canceled');
```

`status` takes names or numbers.

| Name | Value | Meaning |
|---|---|---|
| `scheduled` | 1 | Scheduled |
| `active` | 2 | Running |
| `completed` | 3 | Ended |
| `canceled` / `cancelled` | 4 | Canceled |

- Transitions are `scheduled → active → completed` and `scheduled → canceled` only
- Once `completed` / `canceled`, no further changes
- With no fields at all it `die`s (`no event fields to update`)
- `description => undef` clears the description

## Deletion

```perl
$client->delete_scheduled_event($guild_id, $event_id, reason => 'it ended');
```

Returns `1` on success. Note this is a deletion, not a cancellation.

## Attendees

```perl
my $users = $client->get_scheduled_event_users($guild_id, $event_id,
    limit       => 100,
    with_member => 1,
);
```

| Option | Description |
|---|---|
| `limit` | 1–100 (default 100) |
| `with_member` | Include guild member info |
| `before` / `after` | Page by user ID (`before` wins when both given) |

The result is an array of `{ guild_scheduled_event_id, user, member? }`.

## Rules

- Up to **100** `SCHEDULED` / `ACTIVE` events per guild
- Creating requires `CREATE_EVENTS`; modifying / deleting someone else's event
  requires `MANAGE_EVENTS`
- Voice / stage events also need the target channel's `VIEW_CHANNEL` / `CONNECT`
- External events change state automatically on Discord's side at start / end times
- The attendee list is unaffected by `GUILD_MEMBERS` (Privileged Intent)

## Related pages

- [Channel management](channels.md)
- [Guilds / users / invites](guilds.md)
- [Limits](limits.md)
- [CLI](cli.md)
