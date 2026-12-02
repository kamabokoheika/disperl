# Fun (Disperl::Fun)

A small set of functions to add playfulness to your bot. The only dependency
is `Digest::SHA` (core). 8ball and the affinity check are **deterministic**
(same input, same result).

## Table of contents

- [Omikuji](#omikuji)
- [8ball](#8ball)
- [Affinity](#affinity)
- [Using it in a bot](#using-it-in-a-bot)
- [CLI](#cli)
- [Related pages](#related-pages)

## Omikuji

```perl
use Disperl::Fun qw(omikuji);

my $fortune = omikuji();             # daikichi / kichi / chukichi / shokichi / kyo / daikyo
my $fixed   = omikuji('2026-11-23'); # same seed, always the same fortune
```

- Weights: daikichi 15% / kichi 25% / chukichi 20% / shokichi 20% / kyo 15% / daikyo 5%
- Passing a seed (any string) makes it deterministic (e.g. seed it with the
  date for a "fortune of the day")

## 8ball

```perl
use Disperl::Fun qw(eight_ball);

my $answer = eight_ball();              # random answer (20 kinds)
my $answer2 = eight_ball('can I win?'); # same question, same answer
```

- Answers come in 3 flavors with 20 variations: 🟢 (positive) / 🟡 (vague) / 🔴 (negative)
- Passing the question pins the answer via its hash ("the same question gets
  the same answer" style 8ball)

## Affinity

```perl
use Disperl::Fun qw(love);

my $percent = love('Alice', 'Bob');   # 0–100
```

- A custom compression of the SHA256 of the concatenated names
- **The result is the same regardless of name order**, and stable per pair
- If you prefer it to change every time, mix something like the date into one name

## Using it in a bot

A runnable example lives in `examples/fun_bot.pl`. It is also a sample of a
prefix-command bot answering `^omikuji` / `^8ball` / `^love` (requires the
`MESSAGE_CONTENT` intent).

```perl
use Disperl::Fun qw(omikuji eight_ball love);

if ($content =~ /^\^omikuji\z/) {
    $client->send_message($channel, 'fortune: ' . omikuji());
} elsif ($content =~ /^\^8ball\s+(.+)/s) {
    $client->send_message($channel, eight_ball($1));
} elsif ($content =~ /^\^love\s+(\S+)\s+(\S+)/) {
    $client->send_message($channel, sprintf '%s × %s affinity: %d%%', $1, $2, love($1, $2));
}
```

## CLI

```sh
perl test.pl fun-omikuji [--seed S]     omikuji
perl test.pl fun-8ball [question]       8ball (random without a question)
perl test.pl fun-love <name1> <name2>   affinity
```

## Related pages

- [Gateway](gateway.md) (presence text rotation)
- [Tutorial](tutorial.md)
- [CLI](cli.md)
