# Changelog

## 0.21.0

- **Dependencies:** is_relay ^0.21.0 and is_relayed_event_vocabulary
  ^0.7.0, which put the relay on is_logbook_client 0.13.0 and
  is_logbook_format ^0.6.0 (the test-only is_logbook_format moves with
  them). is_relay's `lib/` is unchanged from 0.20.0; is_logbook_client
  0.13.0 adds one write refusal (`RefusedReadsNotOnTrajectory`), which the
  relay never triggers since it writes deliveries, not decisions. Breaking
  only because a package can resolve one is_logbook_format. No code change.

## 0.20.3

- **Lock:** is_content_id 0.2.1, the checked_json 0.6 window's r2 pin.
  0.2.1 only adds `BuildId`; the relay doesn't use it, and the kinds it
  does use are unchanged. No code change.

## 0.20.2

- **Lock:** is_logbook_format 0.5.2, the checked_json 0.6 window's pin.
  0.5.2 adds three refusal reasons (`take-body`, `take-user-not-sender`,
  `driver-version-expected-body`), all final; the relay sends neither a
  `take` nor a `driver-version-expected`. No code change.

## 0.20.1

- **Lock:** is_logbook_format 0.5.1, the checked_json 0.6 window's pin.
  is_logbook_client reaches it at run time. 0.5.1 adds
  `WriteRefusal.retryLater` and `WriteRefusalReason.retryLater`; parsing
  is unchanged. No code change.

## 0.20.0

- **Dependencies:** is_relay ^0.20.0 and is_relayed_event_vocabulary
  ^0.6.0, together. is_relay's library is unchanged. The vocabulary's
  `EventKey.parse` now takes only 1 to 600 printable ASCII characters;
  this package never builds an `EventKey`. No code change.

## 0.19.0

- **Dependencies:** checked_json ^0.6.0, is_relay ^0.19.0 and
  is_relayed_event_vocabulary ^0.5.0; is_logbook_client 0.12.0 and
  is_shapes 0.8.0 come with them. is_relay's, the vocabulary's and the
  client's libraries are unchanged.
- **Changed:** a malformed delivery's reason names the field's whole path:
  `event.thread_ts`, `actions[0].selected_option.value`,
  `container.is_ephemeral`, where it named the key alone. An action that
  is not an object is refused as `actions[0]`, and a `selected_option` that
  is neither null nor an object as `actions[0].selected_option`, each with
  the same 400 as before.
- **Stricter, from checked_json 0.6.0:** a JSON body with a number too
  large for a double (`1e400`), or a fraction written past a double's
  precision whose value is whole (`2.0000000000000001`), is refused 400.
  Slack sends neither.
- **Changed:** a JSON body or interaction payload the decoder refuses is
  logged with the decoder's own reason (`json body: a key named twice in
  one object`), not a fixed list of possible causes. The decoder's reasons
  name no text the sender wrote.

## 0.18.1

- **Lock:** is_shapes 0.7.1 (was 0.7.0), as every dispatch cutover build
  locks it. Its library differs only in a doc comment. No code change.

## 0.18.0

- **New:** `slackRelayServer`, the relay with every Slack setting (path,
  budget, a write-rate bound of its own, `slackRefusalHeaders`), which the
  bin uses.
- **New:** `slackRefusalHeaders`, passed to is_relay's `refusalHeaders`: a
  413 carries `x-slack-no-retry: 1`, since
  bytes over the cap can only be refused again. A 401, 400 or 403 carries
  nothing, so Slack's retries recover those events once the secret, clock,
  parse or `SLACK_TEAM_IDS` is fixed.
- **Dependencies:** is_relay ^0.18.0, is_relayed_event_vocabulary ^0.4.0,
  and, for tests, is_logbook_format ^0.5.0: the dispatch cutover's set, on
  is_logbook_client 0.11.0. The relay and vocabulary libraries are unchanged
  since is_relay 0.17.0; the format's renamed write refusals still reach
  Slack as a 503.
- **Changed, from is_relay 0.16.0:** a body that breaks off mid-read is
  answered 408, which Slack retries, not 400.

## 0.17.0

- **Stricter:** every field a delivery is read from must be the type Slack
  sends when it is present, or the delivery is `SlackMalformed`, refused 400
  at the gate. 0.16.0 did this for ids, timestamps and `response_url`; now
  it covers the rest as well: a message's `subtype` (a non-string one was
  read as a plain send), `text` and `channel_type`, an edit's and a delete's
  `text` and `previous_message`, `edited`, the event's and the payload's
  `type`, `event`, `authorizations`, `team`, `enterprise`, `user`,
  `channel` and `message` objects, a reaction's `item` and `item.type`, a
  command's `text`, the handshake's `challenge`, a shortcut's
  `message.text`, `actions`, `container` and its `is_ephemeral`, a button's
  `value`, and an option's `value` and label. A field that is absent or
  JSON null still reads as absent, `command` included.
- **Stricter:** a block action's case is decided by its declared `type`
  alone. A `button` is a `SlackButtonClicked` whatever else it carries; a
  `selected_option` is read only on `static_select`, `external_select`,
  `radio_buttons` and `overflow`; any other type is
  `SlackBlockActionNotCovered`, where before a `selected_option` on it made
  an option chosen or cleared.

## 0.16.0

- **Breaking:** Slack's ids and timestamps are types, not `String`s:
  `SlackWorkspaceId`, `SlackEnterpriseId`, `SlackChannelId`, `SlackUserId`,
  `SlackBotId`, `SlackTs`, `SlackCallbackId`, `SlackActionId`,
  `SlackBlockId`, `SlackTriggerId`, `SlackCommandName`, `SlackReactionName`
  and `SlackBlockElementType`. Each is made by `parse`, which takes any
  non-empty text (Slack documents no format for them, so none is guessed),
  keeps the exact characters (`toString` returns them), and equals only its
  own type with the same characters, so a channel id can't stand where a
  user id goes, nor a `bot_id` where a bot user's id goes. Text, option
  values and labels stay `String`.
- **Breaking:** `SlackSigningSecret.sign` takes a `SlackRequestTimestamp`,
  the signed header's characters and its seconds. `SlackWorkspaces.of` takes
  `SlackWorkspaceId`s.
- **Stricter:** an id, ts or `response_url` present in a delivery as
  anything but a string (a number, an object) makes it `SlackMalformed`,
  refused 400 at the gate, where before it was read as absent, which could
  place a reply as a new thread or drop an interaction's reply route. Slack
  retries a 400, and enough of them turn the event subscription off; that
  is the trade for never misreading a delivery.
- **Stricter:** absent means no key, JSON null, or an empty string. These
  fields were kept as `''` when empty and now count as absent: a message's
  `user` (now null); a command's `user_id`, and a reaction's `user`,
  `reaction`, `event_ts` and `item.ts`, which are required, so such a
  delivery is now `SlackMalformed`, as one without them already was.

## 0.15.0

- **Breaking:** on is_relay ^0.15.0, and on is_relayed_event_vocabulary
  ^0.1.0 in place of is_docking_station_api. `slackEventSource` is a
  `RelayedEventSource` from the vocabulary, which is a different type from
  is_docking_station_api 0.18's: a package that names both must take it from
  the vocabulary. The relay wire is unchanged. slack_relay no longer depends
  on the docking station's API at all, so a breaking release of it no longer
  forces one here.
- is_relay 0.15.0 brings is_logbook_client 0.7.0, and the vocabulary needs
  is_logbook_format ^0.2.0, so the tests' dev dependency moves to it.
  is_shapes stays locked at 0.7.0.

## 0.14.0

- **Breaking:** on is_relay ^0.14.0, which moves is_logbook_client to
  ^0.6.0. No code change. is_logbook_client 0.6.0 re-exports nothing, so
  the tests take `Kind` from is_logbook_format and `ObjectId` from
  is_content_id, both now named as dev dependencies, and is_logbook_client
  is no longer one: nothing here imports it. is_shapes stays locked at
  0.7.0.

## 0.13.0

- **Breaking:** on checked_json ^0.5.0, is_docking_station_api ^0.18.0 and
  is_relay ^0.13.0, which bring in is_shapes ^0.7.0; is_logbook_client
  (for tests) moves to ^0.5.0 with them. No code change. checked_json 0.5.0
  only adds readers (`strictly`, `parsed`, `oneOf`, `decoded`) and
  reimplements its typed readers as shared code; `JsonObject.decode`, the
  door this package reads a signed body through, accepts and refuses what
  it did, 512-deep nesting limit included. Nothing here catches
  `JsonFieldException`, which 0.17.0 replaced in the docking station's
  refusals, and nothing names an is_shapes type.
- `pubspec.lock` is committed, so the relay program is built from a tag
  against the versions it was tested with. It locks is_shapes 0.7.0, as the
  other programs on this line do. A package depending on is_slack_relay
  ignores it.

## 0.12.0

- **Breaking:** on is_docking_station_api ^0.16.0 and is_relay ^0.12.0. No
  code change: slack_relay uses only `RelayedEventSource` from the docking
  station's API. What 0.16.0 changes is for followers and modules: new
  cases on `DecisionReadForTrajectoryFollowers`, `TranslatedEvent`,
  `EventAboutEarlierMessage` and `EventNotAdmittedToMission` (among them
  `PersonChoseCallSettings`, `SettingsChoiceHasNoTrajectory` and
  `CallSettingsChosenRead`), the `CallSettingsChosen` entry, and a
  required `logbookId:` on `readForTrajectoryFollowers`, which no longer
  hashes an entry into an `EntryId`.

## 0.11.0

- **Breaking:** a new `SlackDelivery` case, `SlackDeliveredInteraction`,
  holding a `SlackInteraction`, so a switch over `SlackDelivery` needs a
  case for it. `slackRecordedInteraction` reads one back, as
  `slackRecordedEvent` reads an event.
- Interactions are read. Before, an interaction's form, whose one `payload`
  field holds JSON naming its team under `team.id`, was refused 400 for
  having no `team_id`. Now:
  - a `message_action` is a `SlackMessageShortcut`: who chose it, the
    callback id, the channel, the message's ts, author and text, the
    conversation anchor by `SlackMessage.threadTs`'s rule, and the
    `response_url`;
  - a `block_actions` is a `SlackBlockActions`: the channel, the holding
    message's ts, whether it was ephemeral, its `thread_ts` when Slack sends
    the message, the `response_url`, and each action as a
    `SlackOptionChosen`, `SlackOptionCleared`, `SlackButtonClicked` or
    `SlackBlockActionNotCovered`;
  - a global `shortcut`, `view_submission`, `view_closed`,
    `block_suggestion` and `interactive_message` are `SlackNotCovered`.
  The payload is read by checked_json's rules, like a JSON body. An
  interaction's workspace is `team.id`, else `user.team_id` for an org-wide
  install, and its enterprise is `enterprise.id`.
- **Breaking:** a `response_url` is a `SlackResponseUrl`, which parses only
  an https URL on `hooks.slack.com` with no port or user, on interactions
  and on `SlackCommand.responseUrl`, which was a `String`. A command or
  interaction whose `response_url` is anything else is `SlackMalformed`; one
  absent, null or empty has none. A sender handed one can't be pointed
  anywhere but Slack. The path is not checked, since Slack fixes no form
  for it.
- **Breaking:** a form body that names a field twice is `SlackMalformed`.
  Before, the later field won, so one signed body could be read two ways,
  as a JSON key named twice could before 0.7.0.
- Each is recorded and answered with an empty 200, the acknowledgement
  Slack needs within 3 seconds. The relay still sends nothing.

## 0.10.0

- **Breaking:** on is_docking_station_api ^0.15.0 and is_relay ^0.11.0. No
  code change; nothing here uses the admission placements, the decision
  entry kind or the trajectory-follower reader that 0.15.0 reshapes, and
  a relay's entries are byte-for-byte the same under both.

## 0.9.0

- **Breaking:** on is_docking_station_api ^0.14.0 and is_relay ^0.10.0,
  which brings in is_conversation_vocabulary ^0.3.0. No code change; nothing
  here uses `ReplyEndpoint` or the removed `path_start.dart`.

## 0.8.0

- **Breaking:** a `message_changed` is a `SlackMessageEdited` and a
  `message_deleted` a `SlackMessageDeleted`, two new `SlackEvent` cases;
  `SlackMessageSubtype.messageChanged` and `.messageDeleted` are gone, so a
  `SlackMessage` can't be either. Before, both were read as a `SlackMessage`
  from the outer event, which Slack leaves almost empty: the anchor was the
  time of the edit or delete, and `user` and `text` were null.
- `SlackMessageEdited` is read from the nested `message`: its own ts, the
  anchor (`thread_ts`, else its ts), author, bot id, text, and from
  `message.edited` who edited it and when. `previous_message`'s text when
  Slack sends it.
- `SlackMessageDeleted` carries `deleted_ts`, the time of the delete, and,
  from `previous_message` when Slack sends it, the anchor, author and text.
  Without `previous_message` its `threadTs` is null. Slack names no one who
  deleted the message, so neither does this.
- **Breaking:** on is_relay ^0.9.0, is_docking_station_api ^0.12.0 and
  checked_json ^0.4.2. Nothing here uses what changed in the docking
  station's API.

## 0.7.1

- Fixed: a JSON body nested about 10,000 levels deep made
  `readSlackDelivery` (and so `slackRecordedEvent` and the relay) throw a
  `StackOverflowError`, from checked_json 0.4.0's recursive copy in
  `JsonObject.parse`. Only a Slack-signed body could reach it in the relay.
  On checked_json ^0.4.1, a JSON body is read with `JsonObject.decode`, and
  one nested past 512 levels is `SlackMalformed`.
- `SlackSigningSecret.sign` feeds the HMAC the prefix and the body
  separately, instead of copying the body into a new list first.

## 0.7.0

- **Breaking:** on checked_json ^0.4.0, is_docking_station_api ^0.11.0 and
  is_relay ^0.8.0. `slackEventSource` is the docking station's type, which
  is why this is breaking; nothing here names a type that moved to
  is_conversation_vocabulary, or `MessageSaid`.
- A JSON body that names a key twice (at any depth, keys compared once
  unescaped) or holds an integer past 2^53 - 1 is now `SlackMalformed`.
  Before, `jsonDecode` kept the last of a repeated key without a word, so a
  signed body could carry two `team_id`s and be read by the second.
- Dev: is_logbook_client ^0.4.0.

## 0.6.0

- **Breaking:** on is_docking_station_api ^0.8.0 and is_relay ^0.5.0. The
  docking station's reply types now come from
  is_conversation_reply_vocabulary. Nothing here names a reply type, and `RelayedEventSource`, `encodeRelayedEvent` and
  `RelayedEvent.read` are the same from 0.7.0 to 0.8.0. It is breaking only
  because `slackEventSource` is the docking station's type, and it lets a
  consumer leave the old is_reply_vocabulary behind.

## 0.5.0

- **Breaking:** on is_docking_station_api ^0.7.0 and is_relay ^0.3.0.
  Nothing here changed: `RelayedEventSource`, `encodeRelayedEvent` and
  `RelayedEvent.read` are the same from 0.4.0 to 0.7.0, and so is the
  logbook's JSON for a relayed event. It is breaking only because
  `slackEventSource` is the docking station's type, so a consumer has to be
  on the same range. That lets is_slack_module use 0.7.0's
  `RepliesInSlackConversation`.

## 0.4.0

- **Breaking:** `constantTimeEquals` is no longer exported from here; it
  is is_relay's (^0.2.0), the same function.
- **Breaking:** on is_relay. `SlackDeliveryCheck` implements
  `ChecksDeliveries`, and is_relay's `RelayServer` serves it, records each
  delivery and answers. Removed: `SlackRelay` and its `onEvent`, `slackGate`
  and its decision types, `SlackSourceSpec`, the signature-digest replay
  cache, the wake filter, and the relay's own logbook write. The logbook is
  the relay's only way out.
- Every authentic delivery from an allowed workspace is recorded:
  `url_verification` (answered `{"challenge"}`), slash commands, and event
  types no `SlackEvent` covers. The translator decides what each means.
- `SlackSigningSecret`, which can't be empty, and `SlackWorkspaces`, the
  allowlist, which can't be empty either: there is no "any workspace". Its
  set is copied and can't be changed after the check is built.
- `bin/slack_relay.dart` warns when it binds plain HTTP off loopback.
- `SlackNotCovered.workspace`, so the allowlist applies to deliveries no
  `SlackEvent` covers.
- `bin/slack_relay.dart` runs a relay from `SLACK_SIGNING_SECRET`,
  `SLACK_TEAM_IDS` and `LOGBOOK_SOCKET`.
- Fixed: a signed form body with a raw character above 127 (`text=café`)
  threw an `ArgumentError` out of `Uri.splitQueryString`, which ends an
  is_relay process. Form bodies are now decoded by hand, which can't throw,
  and the percent-encoding pre-check that guarded only one of its two
  throwing paths is gone.
- `Content-Type` decides nothing: it is outside the signature.
- Fixed: an `X-Slack-Request-Timestamp` past year 9999 threw a
  `RangeError` before the signature was checked. The timestamp is now
  compared in whole seconds within a bounded range.

## 0.3.2

- Fixed: a signed form body with a raw character above 127 (`text=café`)
  made the gate throw an `ArgumentError` out of `Uri.splitQueryString`,
  which `SlackRelay`'s `on Exception` didn't catch. Form bodies are now
  decoded by hand, which can't throw, as in 0.4.0.

## 0.3.1

- Fixed: an `X-Slack-Request-Timestamp` past year 275760 made the gate
  throw a `RangeError` before the signature was checked, which
  `SlackRelay`'s `on Exception` didn't catch. Timestamps outside 0 to year
  9999 are now rejected.

## 0.3.0

- `readSlackDelivery(Uint8List)` and `slackRecordedEvent(Uint8List)`: the
  pure parse, taken out of `slackGate`. The gate calls it after verifying,
  and a consumer calls it on bytes read back from the logbook. The shape is
  sniffed (JSON if it starts with `{`, otherwise a form), so it needs no
  content type. A bad percent-encoding in a form body is now refused.
  Before, it threw an `ArgumentError` out of the gate.
- New typed fields: `SlackEvent.deliveredForUser` (from
  `authorizations[].user_id`) and `SlackEvent.enterprise`
  (`enterprise_id`), plus `SlackMessage.botId` and
  `SlackMessage.channelType` (`SlackChannelType`).
- **Breaking:** `SlackMessage.subtype` is a `SlackMessageSubtype` enum,
  with `unnamed` for a subtype it doesn't name.
- **Breaking:** `SlackSourceSpec.wakeEventTypes` is a
  `Set<SlackEventType>`.
- **Breaking:** `rawEvent` is `Map<String, Object?>`.
- **Breaking:** `SlackRelay` takes a required `record`
  (`LogbookWriter(socket).write`, or null). Every triggered delivery is
  recorded as `slack-event` before Slack is answered, and anything but a
  written or already-recorded entry is answered 503.
- Loads `is_lint_rules`.

## 0.2.0

- **Breaking:** what the gate hands on is a typed `SlackEvent`, not a
  "doorbell" map. "Doorbell" came from relays whose notice carries nothing
  and sends the reader off to fetch; Slack's carries the person's words
  inline, same as a slash command's argument, so the name said the opposite
  of the one thing that matters about it (mirrors `is_teams_module`'s same
  rename, in flight on its own `refactor/arrival` branch as this landed).
  `SlackGateDecision.message` is now `.event`; `SlackRelay.onDoorbell` is
  now `.onEvent`.
- `SlackEvent` (sealed): `SlackMessage` (app_mention and plain message, any
  subtype), `SlackReactionAdded`, `SlackReactionRemoved`, `SlackCommand`.
  Typed fields instead of a `Map<String, dynamic>`; same information as
  before, read once in the gate instead of downstream. Deliberately has no
  `actor` — that stays a domain concern in the consuming module.

## 0.1.0

- Extracted from `is_slack_module`'s `slack_gate.dart` and the generic half
  of its `SlackBot`, into its own package, on the same ingress/domain split
  `is_github_relay` already has from its consumers.
- `slackGate`: moved verbatim — pure signature/timestamp/replay checking,
  no change in behaviour.
- `SlackRelay`: new. Owns the HTTP bind, body cap and timeout, replay cache,
  and per-outcome ACKs that `SlackBot` used to own directly; hands decisions
  on to a generic `onDoorbell` callback instead of a mirror/receiver.
