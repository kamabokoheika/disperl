# Configuration (.env)

`Disperl::Config` is a small loader that reads `.env` into `%ENV`. No extra
modules.

## Usage

```perl
use FindBin;
use lib "$FindBin::Bin/lib";
use Disperl::Config qw(load_dotenv);

load_dotenv("$FindBin::Bin/.env");
```

`load_dotenv($file)`:

- Returns `1` when read; **does nothing and returns `0`** when the file is
  missing (it does not `die`)
- **Does not overwrite already-set environment variables** (real env > `.env`)
- Supports both CRLF / LF line endings
- Strips a UTF-8 BOM from the first line

## Variables

| Variable | Required | Description |
|---|---|---|
| `DISCORD_TOKEN` | required | Bot token (no `Bot ` prefix) |
| `DISCORD_CHANNEL_ID` | required | Destination channel ID |
| `DISCORD_APPLICATION_ID` | optional | Application ID; defaults to the bot's user ID |
| `DISCORD_CLIENT_ID` | optional | OAuth2 client ID (used in the [OAuth2](oauth2.md) example) |
| `DISCORD_CLIENT_SECRET` | optional | OAuth2 client secret (**never commit**) |
| `DISCORD_PUBLIC_KEY` | optional | App public key (used by [HTTP interactions](http-interactions.md)) |

```sh
DISCORD_TOKEN=xxxxxxxx
DISCORD_CHANNEL_ID=123456789012345678
# DISCORD_APPLICATION_ID=123456789012345678
# DISCORD_CLIENT_ID=123456789012345678
# DISCORD_CLIENT_SECRET=xxxxxxxx
# DISCORD_PUBLIC_KEY=xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
```

## Format

Supported syntax:

```sh
# comment
KEY=value
KEY = value                  # inline comments are stripped from the value
KEY="quoted value"           # quoted content is kept as-is (# included)
KEY="quoted value" # comment  # anything after the closing quote can be a comment
export KEY=value             # an export prefix is fine
```

- Keys are `[A-Za-z_][A-Za-z0-9_]*`
- Unparseable lines are ignored (no error)
- Single / double quotes both work; a missing closing quote is treated as an inline comment
- Values are read as **raw bytes**; save the file as UTF-8 when it contains non-ASCII

## Precedence

```
real environment variables  >  .env
```

On CI or in production, skip `.env` entirely and set environment variables.

```sh
DISCORD_TOKEN=xxx perl test.pl check
```

## Notes

- PowerShell's `>` redirection can produce UTF-16; save `.env` as UTF-8 in an editor
- A BOM is tolerated, but no-BOM is recommended
- `.env` is gitignored. Never commit tokens

## Related pages

- [Troubleshooting](troubleshooting.md)
