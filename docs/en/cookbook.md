# Cookbook (find by what you want to do)

An index to look methods up from "I want to ...". See the page in the
"Details" column for full method descriptions.

```perl
# the basic call shape (a Client method)
my $result = $client->method_name($id, %opts);
```

## Table of contents

- [Messages](#messages)
- [Reactions](#reactions)
- [Attachments](#attachments)
- [Polls](#polls)
- [Threads and forums](#threads-and-forums)
- [Channels and permissions](#channels-and-permissions)
- [Roles, members, moderation](#roles-members-moderation)
- [Guilds](#guilds)
- [Scheduled events](#scheduled-events)
- [Emojis, stickers, sounds, stage](#emojis-stickers-sounds-stage)
- [Interactions and commands](#interactions-and-commands)
- [Webhooks](#webhooks)
- [Gateway](#gateway)
- [Voice](#voice)
- [Monetization, OAuth2, other](#monetization-oauth2-other)
- [Recipes](#recipes)
- [Related pages](#related-pages)

## Messages

| I want to | Use | Details |
|---|---|---|
| Send | `send_message` | [Messages](messages.md) |
| Edit / delete | `edit_message` / `delete_message` | [Messages](messages.md) |
| Fetch one | `get_message` | [Messages](messages.md) |
| View history | `get_messages` | [Messages](messages.md) |
| Walk the whole history | `each_message` | [Pagination](pagination.md) |
| Search within a guild | `search_guild_messages` | [Messages](messages.md) |
| Reply | `send_message` (`reply_to`) | [Messages](messages.md) |
| Show typing | `send_typing` | [Messages](messages.md) |
| Pin / unpin / list | `pin_message` / `unpin_message` / `get_channel_pins` | [Messages](messages.md) |
| Bulk delete | `bulk_delete_messages` | [Messages](messages.md) |
| Crosspost an announcement | `crosspost_message` | [Messages](messages.md) |

## Reactions

| I want to | Use | Details |
|---|---|---|
| Add / remove | `add_reaction` / `remove_reaction` | [Messages](messages.md) |
| Remove only mine (the bot's) | `delete_user_reaction` | [Messages](messages.md) |
| List who reacted | `get_reactions` | [Messages](messages.md) |
| Remove all | `delete_all_reactions` | [Messages](messages.md) |
| Remove one emoji | `delete_emoji_reactions` | [Messages](messages.md) |

## Attachments

| I want to | Use | Details |
|---|---|---|
| Attach with a body | `send_message` (`files` / `files_data`) | [Messages](messages.md) |
| Send a file | `send_file` / `send_file_data` | [Messages](messages.md) |
| Send several | `send_files` / `send_files_data` | [Messages](messages.md) |
| Remove existing attachments | `edit_message` (`attachments => []`) | [Messages](messages.md) |

## Polls

| I want to | Use | Details |
|---|---|---|
| Create a poll | `send_message` (`poll`) | [Messages](messages.md) |
| End a poll | `end_poll` | [Messages](messages.md) |
| List voters | `get_poll_answer_voters` | [Messages](messages.md) |

## Threads and forums

| I want to | Use | Details |
|---|---|---|
| Create a thread | `create_thread` | [Threads](threads.md) |
| Create a thread from a message | `create_thread_from_message` | [Threads](threads.md) |
| List active / archived | `get_active_threads` / `get_archived_threads` | [Threads](threads.md) |
| Join / leave | `join_thread` / `leave_thread` | [Threads](threads.md) |
| Add / remove members | `add_thread_member` / `remove_thread_member` | [Threads](threads.md) |
| Change the name or rate limit | `update_thread` | [Threads](threads.md) |
| Archive / unarchive | `archive_thread` / `unarchive_thread` | [Threads](threads.md) |
| Post to a forum | `create_forum_post` | [Forums / media](forums.md) |
| Validate tags and ordering | `Disperl::Forum` | [Forums / media](forums.md) |

## Channels and permissions

| I want to | Use | Details |
|---|---|---|
| Create / edit / delete a channel | `create_guild_channel` / `update_channel` / `delete_channel` | [Channel management](channels.md) |
| Reorder channels | `modify_channel_positions` | [Channel management](channels.md) |
| Set / remove permission overwrites | `edit_channel_permissions` / `delete_channel_permission` | [Channel management](channels.md) |
| List a channel's invites | `get_channel_invites` | [Channel management](channels.md) |
| Follow another guild's channel | `follow_channel` | [Channel management](channels.md) |
| Change the voice status | `set_channel_voice_status` | [Channel management](channels.md) |
| Convert permission names to bits | `permission_bits` / `permission_names` | [Channel management](channels.md#permission-bits) |
| Compute effective permissions | `guild_permissions` / `channel_permissions` | [Members](members.md#effective-permissions) |
| Compute effective permissions server-side | `get_channel_member_permissions` etc. | [Members](members.md#effective-permissions) |

## Roles, members, moderation

| I want to | Use | Details |
|---|---|---|
| List / fetch roles | `get_guild_roles` / `get_guild_role` | [Roles](roles.md) |
| Create / edit / delete a role | `create_guild_role` / `update_guild_role` / `delete_guild_role` | [Roles](roles.md) |
| Reorder roles | `modify_guild_role_positions` | [Roles](roles.md) |
| Grant / remove a role | `add_guild_member_role` / `remove_guild_member_role` | [Members](members.md) |
| List members | `get_guild_members` / `each_guild_member` | [Members](members.md) |
| Search members | `search_guild_members` | [Members](members.md) |
| Fetch one member | `get_guild_member` | [Members](members.md) |
| Change nickname, mute, timeout | `modify_guild_member` | [Members](members.md) |
| Change my own nickname | `update_current_member_nick` | [Members](members.md) |
| Kick | `kick_guild_member` | [Members](members.md) |
| Ban / unban | `ban_guild_member` / `unban_guild_member` | [Members](members.md) |
| List bans | `get_guild_bans` / `each_guild_ban` | [Members](members.md) |
| Bulk ban | `bulk_ban_guild_members` | [Members](members.md) |
| Count / run a prune | `get_guild_prune_count` / `begin_guild_prune` | [Members](members.md) |
| View moderation history | `get_guild_audit_log` / `each_audit_log_entry` | [Audit log](audit-log.md) |
| Manage AutoMod rules | `create_guild_automod_rule` etc. | [AutoMod](automod.md) |
| Approve / reject join requests | `update_guild_member_verification` | [Guild admin](guild-admin.md) |

## Guilds

| I want to | Use | Details |
|---|---|---|
| Fetch / change guild info | `get_guild` / `update_guild` | [Guilds](guilds.md) |
| List channels | `get_guild_channels` | [Channel management](channels.md) |
| Count members per role | `get_guild_role_member_counts` | [Guilds](guilds.md) |
| Change incident actions | `update_guild_incident_actions` | [Guild admin](guild-admin.md) |
| Manage the welcome screen | `get_guild_welcome_screen` / `update_guild_welcome_screen` | [Guild settings](guild-settings.md) |
| Manage onboarding | `get_guild_onboarding` / `update_guild_onboarding` | [Guild settings](guild-settings.md) |
| Manage integrations | `get_guild_integrations` etc. | [Guild admin](guild-admin.md) |
| Manage templates | `get_guild_templates` / `sync_guild_template` etc. | [Guild admin](guild-admin.md) |
| List voice regions | `get_voice_regions` | [Guild admin](guild-admin.md) |
| Get / change the widget | `get_guild_widget` / `update_guild_widget` | [Applications](applications.md) |
| Get the preview / vanity URL | `get_guild_preview` / `get_guild_vanity_url` | [Applications](applications.md) |
| List joined guilds | `get_current_user_guilds` | [Guilds](guilds.md) |
| Open a DM channel | `create_dm` | [Guilds](guilds.md) |
| Create / view / delete invites | `create_invite` / `get_invite` / `delete_invite` | [Guilds](guilds.md) |
| Manage invite target users | `add_invite_target_user` etc. | [Guild admin](guild-admin.md) |

## Scheduled events

| I want to | Use | Details |
|---|---|---|
| List / fetch events | `get_scheduled_events` / `get_scheduled_event` | [Scheduled events](events.md) |
| Create / modify / delete | `create_scheduled_event` / `update_scheduled_event` / `delete_scheduled_event` | [Scheduled events](events.md) |
| List attendees | `get_scheduled_event_users` | [Scheduled events](events.md) |

## Emojis, stickers, sounds, stage

| I want to | Use | Details |
|---|---|---|
| Manage emojis | `create_guild_emoji` etc. | [Emojis / stickers](emojis-stickers.md) |
| Manage app emojis | `get_application_emojis` etc. | [Emojis / stickers](emojis-stickers.md) |
| Manage stickers | `create_guild_sticker` etc. | [Emojis / stickers](emojis-stickers.md) |
| View sticker packs | `get_sticker_packs` / `get_sticker_pack` | [Emojis / stickers](emojis-stickers.md) |
| Manage sounds | `create_guild_soundboard_sound` etc. | [Emojis / stickers](emojis-stickers.md) |
| Play a sound | `send_soundboard_sound` | [Emojis / stickers](emojis-stickers.md) |
| Start / change / end a stage | `create_stage_instance` / `update_stage_instance` / `delete_stage_instance` | [Stage](stage.md) |

## Interactions and commands

| I want to | Use | Details |
|---|---|---|
| Receive (buttons / commands etc.) | the Gateway's `on_interaction` etc. | [Interactions](interactions.md) |
| Reply in place | `reply_interaction` | [Interactions](interactions.md) |
| Show "thinking..." | `defer_interaction` | [Interactions](interactions.md) |
| Rewrite the message | `update_interaction_message` | [Interactions](interactions.md) |
| Show a modal | `reply_modal` | [Interactions](interactions.md) |
| Return choices (autocomplete) | `autocomplete_interaction` | [Interactions](interactions.md) |
| Send an extra message | `create_followup_message` | [Interactions](interactions.md) |
| Define a command | `command` / `option` | [Command builders](commands.md) |
| Register only the diff | `sync_commands` | [Command builders](commands.md) |
| Route commands / buttons | `Disperl::Router` | [Router](router.md) |
| Add a cooldown | `command(..., cooldown => seconds)` | [Router](router.md) |
| Receive without the Gateway | `Disperl::HttpInteractions` (signature verification / PING) | [HTTP interactions](http-interactions.md) |
| Receive install / purchase events | `Disperl::EventWebhooks` (Webhook Events) | [Webhook Events](event-webhooks.md) |
| Register / delete a command | `register_guild_commands` / `delete_guild_command` etc. | [Interactions](interactions.md) |
| Set command permissions | `edit_application_command_permissions` | [Applications](applications.md) |
| View app info | `get_current_application` | [Applications](applications.md) |

## Webhooks

| I want to | Use | Details |
|---|---|---|
| Execute | `execute_webhook` | [Webhooks](webhooks.md) |
| Send Slack / GitHub compatible | `execute_slack_webhook` / `execute_github_webhook` | [Webhooks](webhooks.md) |
| Create / list / edit / delete | `create_webhook` / `get_channel_webhooks` / `edit_webhook` / `delete_webhook` | [Webhooks](webhooks.md) |
| Work with sent messages | `get_webhook_message` / `edit_webhook_message` / `delete_webhook_message` | [Webhooks](webhooks.md) |

## Gateway

| I want to | Use | Details |
|---|---|---|
| Connect and receive events | `Disperl::Gateway`'s `run` | [Gateway](gateway.md) |
| Handle per event | `on_message` / `on_command` / `on_component` etc. | [Gateway](gateway.md) |
| Change presence | `$gw->set_presence` | [Gateway](gateway.md#presence) |
| Request members in bulk | `$gw->request_guild_members` | [Gateway](gateway.md#guild-member-requests) |
| Request sounds | `$gw->request_soundboard_sounds` | [Gateway](gateway.md) |
| Request channel info | `$gw->request_channel_info` | [Gateway](gateway.md) |
| Shard | `shard => [ $id, $count ]` | [Gateway](gateway.md#sharding) |
| Tune reconnections | `reconnect` / `max_reconnects` / `error_backoff` | [Gateway](gateway.md#reconnection) |

## Voice

| I want to | Use | Details |
|---|---|---|
| Join a VC and play audio | `Disperl::Voice` + `Disperl::Voice::Dave` | [Voice](voice.md) |
| Prepare sources (no ffmpeg) | Ogg Opus (48kHz, 20ms) + `Disperl::Voice::Player` | [Voice](voice.md#sources-ogg--player) |
| Play mp3 etc. | `Disperl::Voice::Player` (re-encodes with ffmpeg) | [Voice](voice.md#sources-ogg--player) |
| Use E2EE (DAVE) | `Disperl::Voice::Dave` (effectively required since 2026-03) | [Voice](voice.md#e2ee-dave) |
| Pause / resume / stop | `$voice->pause` / `resume` / `stop_source` | [Voice](voice.md#playback) |

## Monetization, OAuth2, other

| I want to | Use | Details |
|---|---|---|
| View / consume an entitlement | `get_entitlements` / `consume_entitlement` | [Entitlements](entitlements.md) |
| View SKUs / subscriptions | `get_skus` / `get_sku_subscriptions` / `get_subscription` | [Entitlements](entitlements.md) |
| Set role connection metadata | `update_application_role_connection_metadata` | [Role connections](role-connections.md) |
| Update a user's role connection | `update_user_role_connection` | [Role connections](role-connections.md) |
| Get a token with user consent | `Disperl::OAuth2` (`authorize_url` / `exchange_code`) | [OAuth2](oauth2.md#authorization-code--pkce) |
| Get / revoke an app OAuth2 token | `get_client_credentials_token` / `revoke_token` | [OAuth2](oauth2.md) |
| View linked accounts | `get_current_user_connections` | [OAuth2](oauth2.md) |
| Manage group DMs | `create_group_dm` / `add_group_dm_recipient` | [OAuth2](oauth2.md) |
| Change the bot's profile | `modify_current_user` | [Client](client.md) |
| Change app settings | `update_current_application` | [Applications](applications.md) |
| Get an activity instance | `get_application_activity_instance` | [Applications](applications.md) |

## Recipes

### Dump history to a file

```perl
open my $fh, '>:encoding(UTF-8)', 'history.txt' or die $!;
my $count = $client->each_message($channel, sub {
    my ($m) = @_;
    printf {$fh} "[%s] %s: %s\n", $m->{id}, $m->{author}{username}, $m->{content};
});
close $fh;
print "$count items\n";
```

### Enumerate all members

Requires `GUILD_MEMBERS` (Privileged Intent).

```perl
$client->each_guild_member($guild_id, limit => 1000, sub {
    my ($member) = @_;
    my $user = $member->{user};
    print "$user->{id},$user->{username}\n";
});
```

### Check ban reasons

```perl
$client->each_guild_ban($guild_id, sub {
    my ($ban) = @_;
    printf "%s: %s\n", $ban->{user}{username}, $ban->{reason} // '(no reason)';
});
```

### Pick kicks out of the audit log

```perl
$client->each_audit_log_entry($guild_id, action_type => 'MEMBER_KICK', sub {
    my ($entry) = @_;
    print "$entry->{id}\n";
});
```

### Send an embed with buttons

```perl
use Disperl::Components qw(action_row button);

$client->send_message($channel, undef, {
    embeds => [{ title => 'Confirm', description => 'run it?', color => 0x5865F2 }],
    components => [
        action_row(
            button(style => 'success', label => 'Run', custom_id => 'run:yes'),
            button(style => 'secondary', label => 'Cancel', custom_id => 'run:no'),
        ),
    ],
});
```

### Defer then return the result

```perl
$client->defer_interaction($i->{id}, $i->{token}, ephemeral => 1);

# ... slow work ...

$client->edit_interaction_response($i->{application_id}, $i->{token}, 'done');
```

### Send CI notifications through a Webhook

```perl
$client->execute_webhook($webhook_id, $webhook_token, 'deploy finished', username => 'CI');
```

### Group commands and buttons behind the Router

```perl
use Disperl::Commands qw(command option);
use Disperl::Router;

my @commands = (
    command(name => 'ping', description => 'Replies with pong'),
    command(
        name        => 'echo',
        description => 'Echoes the given text',
        options     => [
            option(name => 'text', description => 'text', type => 'string', required => 1),
        ],
    ),
);

# Register only the diff (omit guild_id for a global command)
$client->sync_commands($app_id, \@commands, guild_id => $guild_id);

my $router = Disperl::Router->new(client => $client);
$router->command(ping => sub { $_[0]->reply('pong', ephemeral => 1) });
$router->command(echo => sub { $_[0]->reply($_[0]->option('text')) });

# Buttons whose custom_id starts with 'vote:'
$router->component('vote' => sub {
    my ($ctx) = @_;
    $ctx->update('vote: ' . $ctx->arg(0));
}, cooldown => 3);

my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => [qw(GUILDS)],
    router  => $router,
);

$gw->run;
```

## Related pages

- [Tutorial](tutorial.md)
- [Client](client.md)
- [Gateway](gateway.md)
- [Voice](voice.md)
- [Limits](limits.md)
