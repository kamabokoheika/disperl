# Entitlements / SKU / Subscriptions

APIs for monetizing your bot (premium features, subscriptions). Callable with
the app (bot) token.

## Table of contents

- [Entitlements](#entitlements)
- [SKUs](#skus)
- [Subscriptions](#subscriptions)
- [Disperl::Entitlement](#disperlentitlement)
- [Related pages](#related-pages)

## Entitlements

A user's / guild's rights from purchases or perks.

```perl
# list (filterable)
my $list = $client->get_entitlements($app_id,
    user_id       => $user_id,
    guild_id      => $guild_id,
    sku_ids       => [ $sku_id ],
    exclude_ended => 1,
    limit         => 100,
);

my $one = $client->get_entitlement($app_id, $entitlement_id);

# consume a CONSUMABLE entitlement
$client->consume_entitlement($app_id, $entitlement_id);
```

| Method | Returns | Description |
|---|---|---|
| `get_entitlements($app_id, %opts)` | array | `user_id` / `guild_id` / `sku_ids` / `before` / `after` / `exclude_ended` / `limit` |
| `get_entitlement($app_id, $id)` | hash | Fetch one |
| `consume_entitlement($app_id, $id)` | `1` | Consume a consumable |

- `limit` is 1–100
- `sku_ids` is an array (sent comma-separated)

### Test entitlements

You can create test entitlements to try out the purchase flow.

```perl
my $test = $client->create_test_entitlement($app_id,
    sku_id     => $sku_id,
    owner_id   => $user_id,
    owner_type => 'user_subscription',    # guild_subscription / user_subscription
);

$client->delete_test_entitlement($app_id, $test->{id});
```

| Method | Returns | Description |
|---|---|---|
| `create_test_entitlement($app_id, %opts)` | hash | `sku_id` / `owner_id` / `owner_type` |
| `delete_test_entitlement($app_id, $id)` | `1` | Delete a test entitlement |

- `owner_type` defaults to `user_subscription`
- These are treated as test entitlements, not real ones

## SKUs

The sellable units. Listing is read-only.

```perl
my $skus = $client->get_skus($app_id);
for my $sku (@$skus) {
    print "$sku->{id} $sku->{name} (type: $sku->{type})\n";
}
```

| Method | Returns | Description |
|---|---|---|
| `get_skus($app_id)` | array | SKU list |

## Subscriptions

The list of subscriptions tied to a SKU (issued by the bot itself).

```perl
my $subs = $client->get_sku_subscriptions($sku_id,
    user_id => $user_id,
    limit   => 100,
);

my $one = $client->get_subscription($sku_id, $subscription_id);
```

| Method | Returns | Description |
|---|---|---|
| `get_sku_subscriptions($sku_id, %opts)` | array | `user_id` / `before` / `after` / `limit` |
| `get_subscription($sku_id, $subscription_id)` | hash | One subscription |

## Disperl::Entitlement

Converts Entitlement / SKU types between names and numbers.

```perl
use Disperl::Entitlement qw(
    entitlement_owner_map entitlement_owner_name entitlement_owner_value
    sku_type_map sku_type_name sku_type_value
);

entitlement_owner_value('guild_subscription');   # 1
sku_type_value('subscription');                  # 3
```

| Owner type | Value | SKU type | Value |
|---|---|---|---|
| `GUILD_SUBSCRIPTION` | 1 | `DURABLE` | 1 |
| `USER_SUBSCRIPTION` | 2 | `CONSUMABLE` | 2 |
| | | `SUBSCRIPTION` | 3 |
| | | `SUBSCRIPTION_GROUP` | 4 |

## Related pages

- [App info / command permissions / widget](applications.md)
- [Client](client.md)
- [Limits](limits.md)
- [CLI](cli.md)
