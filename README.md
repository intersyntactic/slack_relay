# is_slack_relay

> **Moved.** `is_slack_relay` now lives in [intersyntactic/slack_conversation_connector](https://github.com/intersyntactic/slack_conversation_connector), under `packages/relay`, with this repo's history. This repo is archived, and nothing new lands here.

Slack's part of an [is_relay](https://pub.dev/packages/is_relay) relay: the
check run on each delivery, and the parse of a delivery's bytes.

Slack's Event Subscriptions, Slash Commands and Interactivity all post to
one URL. A
`RelayServer` from is_relay takes each delivery and runs
`SlackDeliveryCheck` on it. Every authentic delivery is recorded in the
logbook as a `slack-event` entry, and only then is Slack answered. The
logbook is the relay's only way out. A translator downstream reads the entry
back with `slackRecordedEvent`, the same parse the check ran, and decides
what it means. This package knows nothing of mirrors, node shapes or kickoff
records: those belong to the consuming module (`is_slack_module`, for
intersyntactic).

## Running it

`bin/slack_relay.dart` runs one. With the values intersyntactic's own
deployment uses (the logbook's write socket on that box, and a port other
than the default 8086, which is taken there):

```sh
SLACK_SIGNING_SECRET=... SLACK_TEAM_IDS=T0123 \
LOGBOOK_SOCKET=/run/intersyntactic-logbook/logbook.sock PORT=8091 \
dart run is_slack_relay:slack_relay
```

Run it behind a TLS proxy. dart:io doesn't time out header reads, so the
proxy must, and it must log neither headers nor bodies. The logbook writer's
sender table must let the relay's user send `slack-event`, or every
delivery is answered 503.

Or build one yourself:

```dart
// On /webhook/slack, within 2.5 s (Slack sends again after 3 s), at most
// 600 writes a minute, and x-slack-no-retry on a 413.
final relay = slackRelayServer(
  check: SlackDeliveryCheck(
    secret: SlackSigningSecret.parse(secretFromEnv)!,
    workspaces: SlackWorkspaces.parse('T0123')!, // never empty
  ),
  logbook: LogbookSocket.parse(socketFromEnv)!,
);
await relay.serve(await HttpServer.bind(InternetAddress.loopbackIPv4, 8086));
```

## What is here

- `SlackDeliveryCheck`, which implements is_relay's `ChecksDeliveries`.
  - **On the headers**, before any of the body is read, it refuses a
    missing or stale `X-Slack-Request-Timestamp` (more than 5 minutes off
    either way) and a missing `v0=` signature. `Content-Type` decides
    nothing: it is outside the signature, and the parse reads the shape
    from the signed bytes.
  - **On the body**, it compares the HMAC over `v0:<timestamp>:<body>` in
    constant time, then checks the workspace against the allowlist. Signed
    bytes that are no Slack delivery are refused 400.
  - **What gets recorded:** everything else, including event types no
    `SlackEvent` covers, slash commands, interactions, and
    `url_verification`, which is answered with its challenge once it is
    recorded. Everything else is answered with an empty 200, which is the
    acknowledgement an interaction needs within 3 seconds.
  - **What it doesn't do:** filter by event type or remember what it has
    seen. The docking station takes each event key once.
- `readSlackDelivery` / `slackRecordedEvent` / `slackRecordedInteraction`:
  the pure parse of one delivery's bytes. No signature, no content type:
  the shape is sniffed, JSON if it starts with `{`, a form otherwise, which
  is a slash command's fields or an interaction's one `payload` field of
  JSON. It never throws.
- `SlackInteraction` (sealed; `SlackMessageShortcut`, `SlackBlockActions`):
  a message shortcut chosen, or an element in a message's blocks used, such
  as an option picked from a select (`SlackBlockAction`: `SlackOptionChosen`,
  `SlackOptionCleared`, `SlackButtonClicked`,
  `SlackBlockActionNotCovered`). Each carries the `response_url` a reply
  can go to as a `SlackResponseUrl`, which only parses on Slack's
  `hooks.slack.com`: up to 5 replies within 30 minutes, ephemeral unless
  sent `in_channel`. GovSlack's hosts are not taken, so a GovSlack
  workspace's commands and interactions are refused. A global shortcut, `view_submission`, `view_closed` and
  `block_suggestion` are recorded but not covered. The relay never sends:
  replying, and opening a modal, belong to the consuming module's sender.
- `SlackEvent` (sealed; `SlackMessage`, `SlackMessageEdited`,
  `SlackMessageDeleted`, `SlackReactionAdded`,
  `SlackReactionRemoved`, `SlackCommand`): Slack's own record of what
  happened, with typed fields so no consumer reads Slack's maps by key.
  It carries content directly (a message's text, a reaction's emoji, a
  command's argument), since none of it can be fetched back later. It
  carries no actor: building a Slack actor id is the consuming module's job
  (`SlackActorId`).

## What Slack supplies

is_relay's DESIGN.md asks each source to answer these for itself. Slack's
behaviour is from its docs (Events API, Slash Commands, Handling user
interaction), read on 2026-12-03.

1. **The check.** `SlackDeliveryCheck` is a `ChecksDeliveries`: it records
   the body as Slack signed it and projects nothing, so the bytes a
   translator reads are the bytes the signature covered.
2. **The budget.** `slackRelayBudget` is 2.5 s. Slack wants a 2xx within
   3 s for an event, a slash command and an interaction alike; the other
   0.5 s is for the write and the answer to leave.
3. **The body cap and the write-rate bound.** Bodies are capped at
   is_relay's default of 1 MiB; Slack's deliveries are a few KB.
   `slackRelayServer` bounds each relay's writes at 600 a minute with a
   burst of 100, a busy workspace's events with room after a quiet spell.
4. **What happens after a refusal.** Slack retries an *event* that gets any
   answer but a 2xx, or none within 3 s: once almost at once, again after a
   minute, and a last time after five, each marked with
   `x-slack-retry-num` and `x-slack-retry-reason`. If more than 95% of
   deliveries fail over an hour, Slack turns the app's event subscriptions
   off until someone turns them back on (only for apps getting 1,000 or
   more events an hour). A *slash command* or an *interaction* is not
   retried: the person sees Slack's error and can try again. Slack has no
   API to ask for any of them again, so there is no sweep to run; a command
   or interaction that misses the 3 s is lost, and only the person's retry
   recovers it.

   Only a 413 (a body over the cap) carries `x-slack-no-retry: 1`: those
   bytes stay over the cap, so a retry could only be refused again. Every
   other refusal leaves Slack free to retry. A 401, 400 or 403 for a
   delivery Slack really sent means our secret, clock, parse or
   `SLACK_TEAM_IDS` is wrong, and a retry that lands after the fix (and a
   restart) is recorded. `slackRelayServer`, which the bin uses, passes
   `slackRefusalHeaders` to is_relay's `refusalHeaders`.
5. **What the signature covers.** The HMAC-SHA256 is over
   `v0:<timestamp>:<body>`, keyed by the app's signing secret: the whole
   body and the time it was sent. The check refuses a timestamp more than
   5 minutes off either way, so a captured delivery can be replayed only
   inside that window, and a replay is the same event decided once (point
   7).
6. **Nothing outside the signature decides what is recorded.** The check
   reads two headers, `x-slack-request-timestamp` and `x-slack-signature`,
   and each decides only whether the delivery is authentic. `Content-Type`,
   `x-slack-retry-num` and `x-slack-retry-reason` are not read: the parse
   reads the shape from the signed bytes, so a retry is recorded exactly
   as the first attempt would have been.
7. **Redelivery is harmless.** The relay builds no `EventKey`; the
   consuming module does, from Slack's own ids for what happened, never
   from the delivery. In is_slack_module 0.6.0 (`slack_event_translator.dart`),
   within an address that always names the channel:
   - a message is `message:<ts>`, its own `event.ts`;
   - a `reaction_added` is `reaction:<item.ts>:<user>:<event_ts>`, the
     message reacted to, who reacted and when.
   A retry or a replayed body carries the same ids, so it gets the same key
   and is decided once, even if its headers or its `at` differ. An
   `app_mention`'s twin, edits, deletes, `reaction_removed`, slash commands
   and interactions are admitted as nothing today, so they have no key.
8. **Configuration fails closed, by not starting.** Without a signing
   secret, a workspace on the allowlist, or the logbook's socket,
   `bin/slack_relay.dart` exits with status 78 before it listens. There is
   no "any workspace" and no empty secret to fall back to. While it is
   down, Slack's events are retried as in point 4 and its commands and
   interactions fail.

The one-time `url_verification` handshake is recorded like any authentic
delivery, and answered with its challenge only once it is; the translator
admits nothing for it.

## Slack app configuration gotchas

Three failures hit while wiring up the first consumer, none obvious from
Slack's own error messages:

- **"This app can only be installed by an admin"** on an otherwise-ordinary
  workspace install. Caused by a stray `admin.invites:read` user scope in
  the manifest — that scope alone marks the whole app Enterprise-only.
  Remove it unless the app genuinely needs it.
- **The manifest editor silently drops `settings.event_subscriptions`** on
  an unrelated edit made through the UI (e.g. adding a bot scope). Slack
  doesn't warn; the subscribed events just stop arriving. Re-check (or
  reapply) the full event subscription list after any manifest-editor save,
  not just the field you meant to change.
- **The `@`-mention handle resolves from `features.bot_user.display_name`,
  not `display_information.name`.** The two are set in different places in
  the manifest and can drift apart; if `@yourbot` isn't matching, check
  `display_name` first.

## Depending on it

```yaml
dependencies:
  is_slack_relay: ^0.20.0
```
