# Interaction router

A small router that dispatches slash commands, buttons / select menus, modals,
and autocomplete by name or `custom_id`.

```perl
use Disperl::Client;
use Disperl::Gateway;
use Disperl::Router;

my $client = Disperl::Client->new(token => $ENV{DISCORD_TOKEN});
my $router = Disperl::Router->new(client => $client);

$router->command(ping => sub {
    my ($ctx) = @_;
    $ctx->reply('pong', ephemeral => 1);
});

$router->component('vote' => sub {
    my ($ctx) = @_;
    $ctx->update('voted: ' . $ctx->arg(0));
});

my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => [qw(GUILDS)],
    router  => $router,
);

$gw->run;
```

## Table of contents

- [Constructor](#constructor)
- [Wiring to the Gateway](#wiring-to-the-gateway)
- [Commands](#commands)
- [Components](#components)
- [Modals](#modals)
- [Autocomplete](#autocomplete)
- [Context](#context)
- [Error handling](#error-handling)
- [Unknown handlers](#unknown-handlers)
- [Related pages](#related-pages)

## Constructor

```perl
my $router = Disperl::Router->new(
    client           => $client,
    separator        => ':',
    on_error         => sub { my ($message, $ctx) = @_; warn $message },
    on_unknown       => sub { my ($kind, $interaction, $label) = @_; },
    error_message    => 'An error occurred while processing',
    cooldown_message => 'please wait a moment',
    warn_unknown     => 1,
);
```

| Argument | Default | Description |
|---|---|---|
| `client` | — | The `Disperl::Client` used to respond. Replaceable later with `set_client` |
| `separator` | `:` | Character that splits `custom_id` into arguments |
| `on_error` | `warn` if unset | Notified when a handler dies: `($message, $ctx)` |
| `on_unknown` | — | Notified when no handler matches: `($kind, $interaction, $label)` |
| `error_message` | `An error occurred while processing` | If unanswered, the error is replied ephemeral. `undef` / empty string disables |
| `cooldown_message` | `please wait a moment` | Reply during cooldown |
| `warn_unknown` | `1` | Whether to `warn` when `on_unknown` is absent |
| `now` | `sub { time() } | Clock for cooldowns (for tests) |

## Wiring to the Gateway

Passing `router => $router` sets up the interaction callbacks automatically.

```perl
my $gw = Disperl::Gateway->new(
    token   => $ENV{DISCORD_TOKEN},
    intents => [qw(GUILDS)],
    router  => $router,
);
```

- Explicit `on_command` / `on_component` / `on_autocomplete` / `on_modal` take precedence
- The Gateway's `on_interaction` does not go through the router; use it only to
  handle every type yourself
- You can attach the router to an existing Gateway with `attach`

  ```perl
  my $gw = Disperl::Gateway->new(token => $token);
  $router->attach($gw);
  ```

- `callbacks` returns the list of callbacks to pass to a Gateway (for tests and custom dispatch)

## Commands

```perl
# command name (lowercase, spaces up to subcommands)
$router->command('ping' => sub { $_[0]->reply('pong') });
$router->command('config get'      => \&config_get);
$router->command('config admin get' => \&config_admin_get);

# fallback when nothing matches
$router->command('*' => sub { $_[0]->reply('unknown') });

# 5-second cooldown per user
$router->command('slow' => \&slow_handler, cooldown => 5);
```

- Command names are lower-cased and consecutive spaces collapsed
- Subcommands / subcommand groups are walked from `INTERACTION_CREATE`'s
  `data.options` into paths like `config admin get`
- Context menus (`USER` / `MESSAGE`) register through the same `command`.
  `High Five` matches as `high five`
- `cooldown` is per **route + user**. During a cooldown, `cooldown_message` is
  replied ephemeral (overridable per route too)

Handlers receive one [Context](#context).

## Components

Dispatches buttons / select menus by `custom_id`.

```perl
# prefix match ('vote' also matches 'vote:yes')
$router->component('vote' => sub {
    my ($ctx) = @_;
    my ($choice) = @{ $ctx->args };     # everything after 'vote:' in custom_id
    $ctx->update("vote: $choice");
});

# exact match
$router->component('vote:yes' => sub { $_[0]->update('agree') });

# regex (captures go to $ctx->captures)
$router->component(qr/^page:(\d+)\z/ => sub {
    my ($ctx) = @_;
    my ($page) = @{ $ctx->captures };
    $ctx->update("page $page");
});
```

Matching precedence:

1. String **exact match**
2. String **prefix match** (longer keys win; `vote:yes` before `vote`)
3. Regex (in registration order)

Arguments from `custom_id`:

- String keys strip the key from the start of `custom_id` and split the rest by `separator`
- One leading separator is removed
  (`vote` + `:yes:blue` → `['yes', 'blue']`)
- A key ending with the separator itself (`menu:`) behaves the same
- Regex captures go to `captures`, not `args`

Select menu choices are read with `$ctx->values` / `$ctx->value`.

## Modals

`custom_id` matching is the same as components. Input values are read with
`$ctx->field($custom_id)`.

```perl
$router->modal('feedback' => sub {
    my ($ctx) = @_;
    my $body = $ctx->field('body');
    $ctx->reply("received: $body", ephemeral => 1);
});
```

`fields` walks Label (type 18) and Action Row (type 1) nesting recursively.

## Autocomplete

```perl
$router->autocomplete('lang' => sub {
    my ($ctx) = @_;
    my $typed = $ctx->focused_value;
    $ctx->suggest([
        { name => 'Perl', value => 'perl' },
        { name => 'Ruby', value => 'ruby' },
    ]);
});

# handle a specific option differently
$router->autocomplete('lang:query' => sub { ... });
```

Matching uses the first hit of:

1. `command path:option name` (e.g. `lang:query`)
2. `data.name:option name`
3. `command path` (e.g. `lang`)
4. `data.name`
5. `*`

- The focused item is available via `focused` / `focused_name` / `focused_value`
- Choices are returned with `suggest(\@choices)` (max 25; `name` / `value` up to 100 chars)
- If no handler is found but a client is present, **empty choices** are returned
  automatically (leaving it unanswered shows a failure on Discord's side)

## Context

The main methods of `Disperl::Router::Context` received by handlers.

### Basics

| Method | Content |
|---|---|
| `interaction` | The received `INTERACTION_CREATE` `d` |
| `client` / `router` / `route` | Client / router / route definition in use |
| `id` / `token` / `type` | Interaction ID / token / type |
| `application_id` / `guild_id` / `channel_id` | The IDs |
| `locale` / `guild_locale` | User / guild locale |
| `context` | Where it happened. `0` guild / `1` bot DM / `2` private channel / `3` group DM |
| `integration_type` | Command origin. `0` guild install / `1` user install (slash commands only) |
| `message` / `member` | The component's source message / the guild member |
| `user` / `user_id` | The invoker (`user` in DMs, `member.user` in guilds) |
| `data` | The `data` hash |

### Commands

| Method | Content |
|---|---|
| `name` | Command name |
| `command_path` | Path like `config admin get` |
| `subcommand` / `subcommand_group` | Trailing subcommand / leading group name |
| `options` / `option($name)` | Option values flattened from subcommands |
| `option('target')` | Returns **the value itself**, not `{ name, type, value }` |

```perl
$router->command('echo' => sub {
    my ($ctx) = @_;
    $ctx->reply($ctx->option('text'));
});
```

### Components / modals

| Method | Content |
|---|---|
| `custom_id` | The received `custom_id` |
| `args` / `arg($i)` | Arguments split by the separator |
| `captures` | Regex captures |
| `values` / `value` | Select menu choices (array / first) |
| `resolved` | `data.resolved` (users / roles / channels) |
| `fields` / `field($custom_id)` | Modal input values |

### Responses

| Method | Content |
|---|---|
| `reply($content, %opts)` | type 4 for the first response; a followup once responded |
| `reply_ephemeral($content, %opts)` | `reply` with `ephemeral => 1` |
| `defer(%opts)` | type 5 (`update => 1` for type 6) |
| `update($content, %opts)` | type 7 (rewrite the component's message in place) |
| `modal($modal_or_opts)` | type 9 (show a modal) |
| `suggest(\@choices)` | type 8 (autocomplete choices) |
| `followup($content, %opts)` | Send an explicit followup |
| `original` / `edit_original` / `delete_original` | Fetch / edit / delete the original response |
| `responded` / `replied` / `deferred` | Whether responded / replied / deferred |

`%opts` is the same as `send_message` (`embeds` / `components` /
`allowed_mentions` / `attachments` / `files`).

> Calling `reply` after `defer` becomes a **followup**. To rewrite the deferred
> first response, use `edit_original`.

```perl
$router->command('slow' => sub {
    my ($ctx) = @_;
    $ctx->defer;                       # "thinking..."
    # ... slow work ...
    $ctx->edit_original('done');       # edit the deferred response
});
```

## Error handling

If a handler dies, the Gateway connection is kept.

- If not yet responded, `error_message` is replied ephemeral
- `on_error` is called with `($message, $ctx)`; otherwise `warn`
- Once responded, no extra reply is sent (only the error is reported)
- The return value is "was it handled": `1` when the handler completed, `0` on `die` or no route

```perl
my $handled = $router->dispatch($interaction);
```

`dispatch` can be called directly without the Gateway, which makes testing easy.

## Unknown handlers

With `on_unknown` you can be notified about unregistered commands / components.

```perl
my $router = Disperl::Router->new(
    client     => $client,
    on_unknown => sub {
        my ($kind, $interaction, $label) = @_;
        warn "no $kind handler: $label\n";
    },
);
```

`$kind` is one of `command` / `component` / `modal` / `autocomplete`.
Without `on_unknown`, it `warn`s when `warn_unknown` is true.

## Related pages

- [Interactions](interactions.md)
- [Command builders](commands.md)
- [Gateway](gateway.md)
- [Components](components.md)
- [Runnable samples](../../examples/README.md)
