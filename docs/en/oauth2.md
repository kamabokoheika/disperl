# OAuth2 / user integrations

Covers endpoints that use **OAuth2 bearer tokens** (which bot tokens cannot
touch) and the **authorization code flow (with PKCE)** for obtaining tokens
with user consent.

> **Note**: Automating user accounts (self-bots) violates Discord's terms.
> This page covers using access tokens obtained through a proper OAuth2 flow.

## Table of contents

- [Authorization code + PKCE](#authorization-code--pkce)
- [Token fetch and revocation](#token-fetch-and-revocation)
- [Authorization info](#authorization-info)
- [User connections](#user-connections)
- [User role connections](#user-role-connections)
- [CLI](#cli)
- [Related pages](#related-pages)

## Authorization code + PKCE

`Disperl::OAuth2` implements the **authorization code flow** for getting an
access token with user consent. It needs no bot token; it works with just
`client_id` / `client_secret` (omittable for public clients).

### Building the authorize URL

```perl
use Disperl::OAuth2;

my $oauth = Disperl::OAuth2->new(
    client_id     => $ENV{DISCORD_CLIENT_ID},
    client_secret => $ENV{DISCORD_CLIENT_SECRET},  # omittable for public clients
    redirect_uri  => 'https://example.com/callback',
    scopes        => [qw(identify guilds)],
);

# store state and the PKCE verifier in your session
my $url      = $oauth->authorize_url(prompt => 'consent');
my $state    = $oauth->last_state;
my $verifier = $oauth->last_pkce->{code_verifier};

# redirect to $url
print "Location: $url\n\n";
```

If you manage `state` / `code_verifier` yourself, pass them directly.

```perl
my $url = $oauth->authorize_url(
    state         => $state,
    code_verifier => $verifier,
);
```

`state` and PKCE are auto-generated when omitted; `state` is stored in
`last_state` and PKCE in `last_pkce`. PKCE is enabled by default; pass
`pkce => 0` to disable it.

| `authorize_url` options | Description |
|---|---|
| `state` | CSRF value; auto-generated when omitted |
| `code_verifier` | PKCE verifier; auto-generated when omitted |
| `code_challenge` / `code_challenge_method` | Hand-rolled PKCE (`S256` / `plain`) |
| `pkce => 0` | Do not use PKCE |
| `scope` / `scopes` | Override the constructor's scopes |
| `redirect_uri` / `client_id` | Override the constructor's values |
| `prompt` | `consent` / `none` |
| `permissions` | Permissions when adding the bot (integer) |
| `guild_id` | The guild to add the bot to |
| `disable_guild_select` | Disable the guild selector |
| `integration_type` | `0` (guild install) / `1` (user install) |

### Callback and token exchange

```perl
my $received = $cgi->param('state');
$oauth->verify_state($state, $received)
    or die "state mismatch\n";

my $token = $oauth->exchange_code(
    $cgi->param('code'),
    code_verifier => $verifier,
) or do {
    my $err = $oauth->last_error;
    die "token exchange failed: $err->{status} $err->{message}\n";
};

print $token->{access_token};
print $token->{expires_in};       # seconds
print $token->{refresh_token};    # not always returned
```

Right after calling `authorize_url` on the same `$oauth` object, the
`code_verifier` is used automatically from `last_pkce`.

| `exchange_code` options | Description |
|---|---|
| `code_verifier` | PKCE verifier; defaults to `last_pkce` |
| `redirect_uri` / `client_id` / `client_secret` | Override the constructor's values |

### Token refresh and revocation

```perl
my $new = $oauth->refresh_token($token->{refresh_token})
    or die "refresh failed: " . $oauth->last_error->{message};

# a new refresh_token may be returned; always store the latest
$token = $new;

$oauth->revoke_token($new->{access_token})
    or die "revoke failed: " . $oauth->last_error->{message};
```

| Method | Returns | Description |
|---|---|---|
| `new(%opts)` | object | `client_id` required. `client_secret` / `redirect_uri` / `scopes` / `ua` etc. |
| `authorize_url(%opts)` | string | Build the authorize URL |
| `pkce_pair($verifier?)` | hash | `code_verifier` / `code_challenge` / `code_challenge_method` |
| `state($bytes?)` | string | A random `state` (default 32 bytes = 43 chars) |
| `verify_state($expected, $received)` | `0` / `1` | Compare `state` values |
| `verify_iss($received)` | `0` / `1` | Verify the authorization redirect's `iss` (RFC 9207) |
| `exchange_code($code, %opts)` | hash / `undef` | Exchange an authorization code for a token |
| `refresh_token($token, %opts)` | hash / `undef` | Refresh an access token |
| `revoke_token($token, %opts)` | `1` / `undef` | Revoke a token |
| `last_error` | hash | The latest error (`status` / `error` / `message`) |
| `last_state` / `last_pkce` | string / hash | The auto-generated `state` / PKCE |

`refresh_token`'s `%opts` accepts `scope` / `scopes` / `client_id` /
`client_secret`; `revoke_token`'s `%opts` accepts `token_type_hint`
(default `access_token`) / `client_id` / `client_secret`.

### Errors and notes

- Exchange, refresh, and revoke return `undef` on failure with `last_error`
  holding `{ status, error, message }`. Network errors have `status` 599
- Use an unguessable `state` and always verify it in the callback
- The callback's `iss` parameter (RFC 9207; Discord always sends
  `https://discord.com`) can be verified with `$oauth->verify_iss($received_iss)`
- Only the session that built the authorize URL holds the PKCE
  `code_verifier`; do not show it to others. `code_challenge_method` should be
  the default `S256`
- Use `client_secret` only server-side; never embed it in browsers or client
  apps. For public clients omit it and use PKCE
- Access / refresh tokens are secrets. Do not leave them in logs or repositories
- Keep scopes minimal (e.g. `identify` / `email` / `guilds` / `guilds.join` /
  `connections` / `role_connections.write`)

## Token fetch and revocation

Client credentials can fetch an app-scoped access token (e.g. updating
commands with `applications.commands.update` via Bearer).

```perl
my $token = $client->get_client_credentials_token(
    $client_id, $client_secret,
    scope => 'applications.commands.update',
);
print $token->{access_token};
print $token->{expires_in};

$client->revoke_token($token->{access_token}, $client_id, $client_secret);
```

| Method | Returns | Description |
|---|---|---|
| `get_client_credentials_token($id, $secret, %opts)` | hash | `access_token` / `token_type` / `expires_in` / `scope` |
| `revoke_token($token, $id, $secret)` | `1` | Revoke a token |

- `%opts` is `scope` (default `applications.commands.update`)
- Sent as `application/x-www-form-urlencoded` (no bot auth header)

> **Updating** command permissions requires a Bearer token
> (see [App info / command permissions / widget](applications.md#command-permissions)).

## Authorization info

```perl
# current authorization info with an OAuth2 access token
my $me = $client->get_oauth2_authorization(bearer => $access_token);
print "$me->{application}{name} / @{ $me->{scopes} }\n";

# your app's info with a bot token (the old OAuth2 endpoint)
my $app = $client->get_bot_application;
```

| Method | Returns | Description |
|---|---|---|
| `get_oauth2_authorization(%opts)` | hash | `GET /oauth2/@me`. `bearer` required |
| `get_bot_application()` | hash | `GET /oauth2/applications/@me`. Works with a bot token |

## User connections

Requires a Bearer token with the `connections` scope.

```perl
my $connections = $client->get_current_user_connections(bearer => $access_token);
for my $c (@$connections) {
    print "$c->{type}: $c->{name}\n";
}
```

| Method | Returns | Description |
|---|---|---|
| `get_current_user_connections(%opts)` | array | `GET /users/@me/connections`. `bearer` required |

## User role connections

Requires a Bearer token with the `role_connections.write` scope.

```perl
my $current = $client->get_user_role_connection($app_id, bearer => $token);

$client->update_user_role_connection($app_id,
    bearer            => $token,
    platform_name     => 'example',
    platform_username => 'kama',
    metadata          => { level => '5' },
);

$client->delete_user_role_connection($app_id, bearer => $token);
```

| Method | Returns | Description |
|---|---|---|
| `get_user_role_connection($app_id, %opts)` | hash | The current connection |
| `update_user_role_connection($app_id, %opts)` | hash | `platform_name` (50 chars) / `platform_username` (100 chars) / `metadata` |
| `delete_user_role_connection($app_id, %opts)` | `1` | Delete the connection |

- For the app-side metadata definitions see
  [Role connection metadata](role-connections.md)
- `metadata` values are strings (up to 100 chars)

## CLI

```sh
perl test.pl oauth2-url <client-id> --redirect-uri URL --scope identify
perl test.pl oauth2-code <code> --client-id ID --redirect-uri URL --code-verifier V
perl test.pl oauth2-refresh <refresh-token> --client-id ID
perl test.pl oauth2-revoke <token> --client-id ID
```

`oauth2-url` also prints `state` and `code_verifier`; pass them to
`oauth2-code` after the authorization. The full command list is in [CLI](cli.md).

## Related pages

- [App info / command permissions / widget](applications.md)
- [Role connection metadata](role-connections.md)
- [Guilds / users / invites](guilds.md)
- [CLI](cli.md)
