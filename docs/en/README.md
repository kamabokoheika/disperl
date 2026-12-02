# disperl documentation (English)

English translations of the [Japanese documentation](../README.md).
The Japanese pages are **canonical**; translations are added progressively
and every page here mirrors the same file name in `docs/`.

If a page you need is not listed yet, read the Japanese version —
the code samples are language-agnostic and the method names are identical.

## Getting started

- [Tutorial](tutorial.md) — your first bot (send → buttons → Gateway → commands)
- [Cookbook](cookbook.md) — find a method by what you want to do
- [Troubleshooting](troubleshooting.md) — symptom-based fixes
- [Glossary](glossary.md) — Discord API terms

## Core

- [Client](client.md) — constructor, return values, errors, rate limits
- [Gateway](gateway.md) — connecting, events, intents, presence, reconnection
- [Voice](voice.md) — voice connections, RTP sending, E2EE (DAVE), Ogg / Player sources
- [Configuration](config.md) — `.env` format and precedence
- [CLI](cli.md) — every `test.pl` command
- [Pagination](pagination.md) — `each_*` helpers that walk lists for you

## Messages & interactions

- [Messages](messages.md) — embeds, components, attachments, polls
- [Components](components.md) — buttons, selects, modals
- [Interactions](interactions.md) — buttons, modals, autocomplete, command registration
- [Router](router.md) — dispatching commands / components / modals
- [Command builders](commands.md) — `command` / `option` builders, validation, diff sync

## Server management

- [Threads](threads.md) — create, list, join, members, archive
- [Forums / media](forums.md) — posts, tags, bodies, attachments, layouts
- [Channels](channels.md) — create, edit, reorder, permission overwrites, delete
- [Roles](roles.md) — create, edit, reorder, delete, colors and icons
- [Members](members.md) — list, search, modify, role grants, kick / ban, prune
- [Guilds / users / invites](guilds.md) — guild info, members, DMs, invites
- [Guild settings](guild-settings.md) — settings, welcome screen, onboarding
- [Guild admin](guild-admin.md) — member screening, integrations, voice regions, bulk bans
- [Applications](applications.md) — app info, command permissions, widget, preview, vanity
- [Stage instances](stage.md) — start, get, modify, end
- [Audit log](audit-log.md) — fetching, filtering, event names, changes
- [AutoMod](automod.md) — rule create / get / modify / delete, triggers, actions
- [Scheduled events](events.md) — create, modify, delete, attendees
- [Emojis / stickers / soundboard](emojis-stickers.md)
- [Webhooks](webhooks.md) — execute, manage, sent messages

## Other integrations

- [OAuth2](oauth2.md) — authorization code + PKCE, token exchange / refresh / revoke
- [HTTP interactions](http-interactions.md) — Interactions Endpoint URL (Ed25519, PING)
- [Webhook Events](event-webhooks.md) — HTTP event delivery (installs, Entitlements, Social SDK)
- [Entitlements / SKU](entitlements.md) — monetization, entitlements, subscriptions
- [Role connections](role-connections.md) — Linked Roles metadata
- [Fun](fun.md) — omikuji / 8ball / affinity helpers
- [Limits](limits.md) — the limits validated before sending

## Related pages

- [Main README (English)](../../README.en.md)
- [Main README (Japanese, canonical)](../../README.md)
