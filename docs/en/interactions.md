# Interactions

Responding to buttons, select menus, modals, autocomplete, and slash commands.
The response APIs authenticate with **ID + token**, so no public HTTP server is
needed.

## Table of contents

- [The 3-second rule](#the-3-second-rule)
- [Received data](#received-data)
- [Response methods](#response-methods)
- [Followups](#followups)
- [Modals](#modals)
- [Autocomplete](#autocomplete)
- [Command registration](#command-registration)
- [Related pages](#related-pages)

## The 3-second rule

The first response must arrive **within 3 seconds** of receiving the
interaction. For slow work, call `defer_interaction` first and send the result
afterwards.

```perl
$client->defer_interaction($i->{id}, $i->{token});          # "thinking..."
# ... slow work ...
$client->edit_interaction_response($app_id, $i->{token}, 'here is the result');
```

## Received data

The Gateway's `on_interaction` / `on_command` / `on_component` / `on_modal` /
`on_autocomplete` receive the `d` of `INTERACTION_CREATE`.

```perl
$i->{id}               # interaction ID (required to respond)
$i->{token}            # token (required to respond)
$i->{application_id}
$i->{type}             # 2=command, 3=component, 4=autocomplete, 5=modal
$i->{data}{name}       # slash command name
$i->{data}{custom_id}  # button / select ID
$i->{data}{values}     # array of selected values
$i->{data}{options}    # command / autocomplete arguments
$i->{data}{components} # modal submit inputs (Label → Text Input nesting)
```

## Response methods

| Method | type | Description |
|---|---|---|
| `reply_interaction($id, $token, $content, %opts)` | 4 | Reply in place. `ephemeral => 1` shows it only to the invoker |
| `defer_interaction($id, $token, %opts)` | 5 | Show "thinking..."; edit later (`ephemeral` allowed) |
| `defer_interaction($id, $token, update => 1)` | 6 | Deferred update of a component message |
| `update_interaction_message($id, $token, $content, %opts)` | 7 | Edit the message the button was on, in place |
| `autocomplete_interaction($id, $token, \@choices)` | 8 | Return autocomplete choices |
| `reply_modal($id, $token, $modal_or_opts)` | 9 | Show a modal |
| `edit_interaction_response($app_id, $token, $content, %opts)` | — | Edit the deferred response later |
| `get_original_interaction_response($app_id, $token)` | — | Fetch the original response (`@original`) |
| `delete_original_interaction_response($app_id, $token)` | — | Delete the original response |
| `create_followup_message($app_id, $token, $content, %opts)` | — | Send an additional message |
| `edit_followup_message($app_id, $token, $message_id, $content, %opts)` | — | Edit a followup (`@original` works too) |
| `delete_followup_message($app_id, $token, $message_id)` | — | Delete a followup |
| `interaction_callback($id, $token, $type, $data, \%opts)` | — | Low-level API. `with_response => 1` returns the response body |

`interaction_callback`'s `$type` accepts the numbers plus these names.

| Name | Numeric |
|---|---|
| `reply` | 4 |
| `deferred` | 5 |
| `deferred_update` | 6 |
| `update` | 7 |
| `autocomplete` | 8 |
| `modal` | 9 |

`%opts` is the same as `send_message` (`embeds` / `components` /
`allowed_mentions` / `attachments`).

Passing `with_response => 1` to `interaction_callback` returns the response
body from Discord (`interaction` / `resource`).

```perl
my $result = $client->interaction_callback(
    $i->{id}, $i->{token}, 4, { content => 'pong' }, { with_response => 1 },
);
print $result->{resource}{message}{id};
```

```perl
# slash command
$client->reply_interaction($i->{id}, $i->{token}, 'pong', ephemeral => 1);

# button
$client->update_interaction_message($i->{id}, $i->{token}, 'clicked');

# read select values
my $value = $i->{data}{values}[0];
```

- Response APIs send **no Authorization header**
- Without `ephemeral`, existing flags are not modified (`flags` is not sent)

## Followups

Not just once after `defer_interaction` — you can send as many messages as you
like while the token is valid.

```perl
$client->defer_interaction($i->{id}, $i->{token});

# edit the original response (@original)
$client->edit_interaction_response($i->{application_id}, $i->{token}, 'first message');

# the second and later ones are followups
$client->create_followup_message(
    $i->{application_id}, $i->{token}, 'second message', ephemeral => 1,
);

# with files
$client->create_followup_message(
    $i->{application_id}, $i->{token}, undef,
    files => [ { filename => 'result.csv', data => $csv } ],
);
```

Extra options for `create_followup_message`:

| Key | Description |
|---|---|
| `ephemeral` | Visible only to the invoker |
| `files` | Attachments (`{ filename, data, content_type? }`, up to 10) |
| `thread_id` | Send into a thread |

- It sets `wait=1` internally, so the sent message is returned
- `edit_followup_message` / `delete_followup_message` accept `@original` to target the original response

To fetch or delete the original response itself, use the dedicated methods.

```perl
my $original = $client->get_original_interaction_response($app_id, $token);
$client->delete_original_interaction_response($app_id, $token);
```

## Modals

```perl
use Disperl::Components qw(label modal text_input);

my $form = modal(
    title      => 'Contact',
    custom_id  => 'contact',
    components => [
        label(
            label     => 'Name',
            component => text_input(custom_id => 'name', max_length => 80),
        ),
    ],
);

$client->reply_modal($i->{id}, $i->{token}, $form);
```

- `title` / `custom_id` / `components` (non-empty) are required; missing ones `die`
- Named arguments also work: `reply_modal($id, $token, title => ..., custom_id => ..., components => [...])`

The submission arrives as `INTERACTION_CREATE` type 5 (`MODAL_SUBMIT`).
`data.components` nests Label → Text Input, so extract `component.custom_id`
and `component.value`.

```perl
my ($name) = map { $_->{component}{value} }
    grep { ($_->{component}{custom_id} // '') eq 'name' }
    @{ $i->{data}{components} || [] };
```

## Autocomplete

Marking a command option with `autocomplete => true` delivers type 4
`INTERACTION_CREATE` while the user types. The option with a true `focused` in
`data.options` holds the value being typed.

```perl
options => [{
    type         => 3,
    name         => 'question',
    description  => 'question',
    required     => JSON::PP::true,
    autocomplete => JSON::PP::true,
}],
```

```perl
$client->autocomplete_interaction($i->{id}, $i->{token}, [
    { name => 'yes/no',     value => 'yes/no' },
    { name => 'agree/disagree', value => 'agree/disagree' },
]);
```

- Up to **25 choices** (over that it `die`s)
- `name` and `value` are required, up to 100 characters each
- An empty array means "no choices"

## Command registration

For the `command` / `option` builders and diff sync see
[Command builders](commands.md). Dispatching received interactions is handled
by the [Router](router.md).

```perl
use JSON::PP;

my $commands = [
    { name => 'ping', description => 'replies pong' },
    {
        name        => 'echo',
        description => 'echoes the text',
        options     => [{
            type        => 3,                # 3 = string
            name        => 'text',
            description => 'text to echo',
            required    => JSON::PP::true,
        }],
    },
];

# guild-only (instant; good for testing)
$client->register_guild_commands($app_id, $guild_id, $commands);

# global (all servers; up to 1 hour to propagate)
$client->register_global_commands($app_id, $commands);

my $registered = $client->get_guild_commands($app_id, $guild_id);
$client->delete_guild_command($app_id, $guild_id, $command_id);
```

| Method | Description |
|---|---|
| `register_guild_commands($app_id, $guild_id, \@commands)` | Register guild commands |
| `register_global_commands($app_id, \@commands)` | Register global commands |
| `get_guild_commands($app_id, $guild_id)` | List |
| `get_global_commands($app_id)` | List |
| `sync_commands($app_id, \@commands, %opts)` | Compare with the remote and apply only the diff |
| `get_guild_command($app_id, $guild_id, $command_id)` | Fetch one |
| `get_global_command($app_id, $command_id)` | Fetch one |
| `create_guild_command($app_id, $guild_id, \%command)` | Create one (upsert) |
| `create_global_command($app_id, \%command)` | Create one (upsert) |
| `edit_guild_command($app_id, $guild_id, $command_id, \%command)` | Edit one |
| `edit_global_command($app_id, $command_id, \%command)` | Edit one |
| `delete_guild_command($app_id, $guild_id, $command_id)` | Delete one |
| `delete_global_command($app_id, $command_id)` | Delete one |

- The application ID is the same as the bot's user ID (`$client->get_current_user->{id}`)
- `register_*` is a `PUT` (**replaces the whole array**). Existing commands disappear
- `name` is required. Except for `USER` (2) / `MESSAGE` (3) types, `description` is required too (missing ones `die`)
- Guild registration is instant; global registration takes up to an hour
- Use `sync_commands` to apply only the diff without deleting existing ones

```perl
my $result = $client->sync_commands(
    $app_id, \@commands,
    guild_id => $guild_id,     # omit for global
    prune    => 0,             # keep commands that only exist remotely
);

print "created: ", scalar @{ $result->{created} }, "\n";
```

### Creating and editing one by one

```perl
# create (upsert; same name updates it)
my $command = $client->create_global_command($app_id, {
    name        => 'ping',
    description => 'replies pong',
});

$client->edit_global_command($app_id, $command->{id}, {
    description => 'replies pong (updated)',
});

# guild commands work the same way
$client->create_guild_command($app_id, $guild_id, { name => 'test', description => 'test' });
$client->edit_guild_command($app_id, $guild_id, $command_id, { description => 'updated' });
```

## Related pages

- [Command builders](commands.md)
- [Router](router.md)
- [HTTP interactions](http-interactions.md)
- [Gateway](gateway.md)
- [Components](components.md)
- [Messages](messages.md)
- [Limits](limits.md)
