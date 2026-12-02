# Role connection metadata (Linked Roles)

Metadata for "Linked Roles", which grant roles automatically based on an
external service. Configured with the app (bot) token; the user side links
via OAuth2.

## Table of contents

- [Fetching and setting metadata](#fetching-and-setting-metadata)
- [Disperl::RoleConnection](#disperlroleconnection)
- [Related pages](#related-pages)

## Fetching and setting metadata

```perl
my $records = $client->get_application_role_connection_metadata($app_id);

$client->update_application_role_connection_metadata($app_id, [
    {
        type        => 'integer_greater_than',
        key         => 'level',
        name        => 'Level',
        description => 'the level reached',
    },
    {
        type        => 'boolean_equal',
        key         => 'is_member',
        name        => 'Member',
        description => 'whether a member of the linked service',
    },
]);
```

| Method | Returns | Description |
|---|---|---|
| `get_application_role_connection_metadata($app_id)` | array | The current metadata |
| `update_application_role_connection_metadata($app_id, $records)` | array | Full replacement |

Each record:

| Key | Description |
|---|---|
| `type` | Comparison type (below) |
| `key` | 1–50 chars of `[a-z0-9_]`. Unique within the app |
| `name` | Up to 100 chars. Display name |
| `description` | Up to 200 chars. Description |

- Max **5 records** (over that it `die`s)
- It is a **full replacement via PUT**
- The user-side linking (OAuth2 `role-connection` updates) cannot be done with
  a bot token

## Disperl::RoleConnection

Converts comparison types between names and numbers.

```perl
use Disperl::RoleConnection qw(
    role_connection_type_map
    role_connection_type_name
    role_connection_type_value
);

role_connection_type_value('integer_greater_than');   # 2
role_connection_type_name(5);                         # BOOLEAN_EQUAL
```

| Name | Value | Meaning |
|---|---|---|
| `INTEGER_LESS_THAN` | 1 | integer less than the value |
| `INTEGER_GREATER_THAN` | 2 | integer greater than the value |
| `DATETIME_LESS_THAN` | 3 | datetime before the value |
| `DATETIME_GREATER_THAN` | 4 | datetime after the value |
| `BOOLEAN_EQUAL` | 5 | boolean equal |
| `BOOLEAN_NOT_EQUAL` | 6 | boolean not equal |

## Related pages

- [App info / command permissions / widget](applications.md)
- [Roles](roles.md)
- [CLI](cli.md)
