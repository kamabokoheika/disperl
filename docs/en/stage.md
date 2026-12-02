# Stage instances

Manages the live "stage" in a stage channel. For creating the stage channel
itself see [Channel management](channels.md).

## Table of contents

- [Starting](#starting)
- [Get, modify, end](#get-modify-end)
- [Disperl::Stage](#disperlstage)
- [Related pages](#related-pages)

## Starting

```perl
my $stage = $client->create_stage_instance(
    $stage_channel_id,
    topic         => 'showcase',
    privacy_level => 'guild_only',    # public / guild_only
);
```

Options for `create_stage_instance($channel_id, %opts)`:

| Key | Description |
|---|---|
| `topic` | (required) 1–120 chars |
| `privacy_level` | `public` (1) / `guild_only` (2) |
| `send_start_notification` | Whether to send a start notification (boolean) |
| `guild_scheduled_event_id` | The scheduled event to attach |

- Requires `MUTE_MEMBERS` in the stage channel
- When attaching a scheduled event, `privacy_level` must be `guild_only`

## Get, modify, end

```perl
my $stage = $client->get_stage_instance($channel_id);

$client->update_stage_instance($channel_id,
    topic         => 'showcase (extended)',
    privacy_level => 'public',
);

$client->delete_stage_instance($channel_id);    # 1 on success
```

| Method | Returns | Description |
|---|---|---|
| `get_stage_instance($channel_id)` | hash | The live stage (`undef` + `last_error` 404 when none) |
| `update_stage_instance($channel_id, %opts)` | hash | `topic` / `privacy_level` |
| `delete_stage_instance($channel_id)` | `1` | End the stage |

- `update_stage_instance` `die`s with no fields (`no stage instance fields to update`)
- Fetching or updating a channel without a live instance returns `404`

## Disperl::Stage

Converts privacy levels between names and numbers.

```perl
use Disperl::Stage qw(
    stage_privacy_map stage_privacy_name stage_privacy_value
);

stage_privacy_value('guild_only');   # 2
stage_privacy_name(1);               # PUBLIC
```

| Name | Value |
|---|---|
| `PUBLIC` | 1 |
| `GUILD_ONLY` | 2 |

## Related pages

- [Channel management](channels.md)
- [Scheduled events](events.md)
- [Limits](limits.md)
- [CLI](cli.md)
