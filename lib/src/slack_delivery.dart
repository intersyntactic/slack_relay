/// Reading one Slack delivery's bytes, once its signature has been checked
/// or once it has come back out of the logbook. Pure: no signature, no
/// clock, no wake set, and no knowledge of how the bytes were stored.
///
/// The bytes carry no content type, so the shape is sniffed: a body whose
/// first non-space byte is `{` is JSON (Events API), anything else is a
/// form. A form is a slash command's fields, or an interaction's, whose one
/// `payload` field holds JSON. Slack sends only those.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';

import 'slack_event.dart';
import 'slack_interaction.dart';
import 'slack_response_url.dart';

/// What one delivery's bytes say.
sealed class SlackDelivery {
  const SlackDelivery();
}

/// An event or command a [SlackEvent] covers.
final class SlackDeliveredEvent extends SlackDelivery {
  const SlackDeliveredEvent(this.event);
  final SlackEvent event;
}

/// An interaction a [SlackInteraction] covers.
final class SlackDeliveredInteraction extends SlackDelivery {
  const SlackDeliveredInteraction(this.interaction);
  final SlackInteraction interaction;
}

/// The one-time `url_verification` handshake: answer with [challenge].
final class SlackHandshake extends SlackDelivery {
  const SlackHandshake(this.challenge);
  final String challenge;
}

/// Well-formed, but not something a [SlackEvent] covers: another payload
/// type, another event type, a reaction on a file. [reason] is for a log.
final class SlackNotCovered extends SlackDelivery {
  const SlackNotCovered(this.workspace, this.reason);

  /// The workspace's team id: every delivery but the handshake names one.
  final String workspace;

  final String reason;
}

/// Not a delivery Slack sends: bad JSON, no team, a field missing. [reason]
/// is for a log, never a response body.
final class SlackMalformed extends SlackDelivery {
  const SlackMalformed(this.reason);
  final String reason;
}

/// Reads [bytes] as Slack sent them. Never throws.
SlackDelivery readSlackDelivery(Uint8List bytes) {
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    return const SlackMalformed('body is not utf-8');
  }
  final Map<String, Object?> payload;
  if (text.trimLeft().startsWith('{')) {
    final decoded = _jsonObject(text);
    if (decoded == null) return const SlackMalformed(_badJson);
    payload = decoded;
  } else {
    final fields = _formFields(bytes);
    if (fields == null) {
      return const SlackMalformed(
        'form body is not form-encoded utf-8, or names a field twice',
      );
    }
    switch (fields) {
      // An interaction: the form's one field of note holds its JSON. A
      // slash command's form never has a `payload`.
      case {'payload': final String json} when !fields.containsKey('command'):
        final decoded = _jsonObject(json);
        if (decoded == null) {
          return const SlackMalformed('interaction payload: $_badJson');
        }
        payload = decoded;
      default:
        payload = fields;
    }
  }

  final type = _PayloadType.of(payload);
  // No team_id on the handshake: the app may not be installed anywhere yet.
  if (type == _PayloadType.urlVerification) {
    return switch (payload) {
      {'challenge': final String challenge} when challenge.isNotEmpty =>
        SlackHandshake(challenge),
      _ => const SlackMalformed('url_verification missing challenge'),
    };
  }

  final team = _teamIdOf(payload);
  if (team == null) return const SlackMalformed('no team_id in payload');
  final enterprise =
      _nonEmpty(payload, 'enterprise_id') ??
      switch (payload) {
        {'enterprise': final Map<Object?, Object?> e} => _nonEmpty(e, 'id'),
        _ => null,
      };

  return switch (type) {
    _PayloadType.eventCallback => _event(payload, team, enterprise),
    _PayloadType.command => _command(payload, team, enterprise),
    _PayloadType.messageAction => _shortcut(payload, team, enterprise),
    _PayloadType.blockActions => _blockActions(payload, team, enterprise),
    _PayloadType.urlVerification ||
    null => SlackNotCovered(team, 'payload type "${payload['type']}"'),
  };
}

const _badJson =
    'json body is not an object, does not parse, names a key twice, '
    'has an integer past 2^53 - 1, or nests past 512 levels';

/// [text] as a JSON object, or null for one that isn't, by checked_json's
/// rules: no repeated key, no unsafe integer, no nesting past 512.
Map<String, Object?>? _jsonObject(String text) {
  try {
    return JsonObject.decode(text).asUncheckedMap();
  } on FormatException {
    return null;
  }
}

/// The interaction in [bytes], or null for anything else: the same parse
/// the gate runs, for a consumer reading recorded deliveries back.
SlackInteraction? slackRecordedInteraction(Uint8List bytes) =>
    switch (readSlackDelivery(bytes)) {
      SlackDeliveredInteraction(:final interaction) => interaction,
      SlackDeliveredEvent() ||
      SlackHandshake() ||
      SlackNotCovered() ||
      SlackMalformed() => null,
    };

/// The event or command in [bytes], or null for anything else. For a
/// consumer reading recorded deliveries back: the same parse the gate runs.
SlackEvent? slackRecordedEvent(Uint8List bytes) =>
    switch (readSlackDelivery(bytes)) {
      SlackDeliveredEvent(:final event) => event,
      SlackDeliveredInteraction() ||
      SlackHandshake() ||
      SlackNotCovered() ||
      SlackMalformed() => null,
    };

/// The payload shapes a [SlackEvent] can be read from.
enum _PayloadType {
  urlVerification,
  eventCallback,

  /// A slash command's form, which has no `type`, only a `command`.
  command,

  /// A message shortcut, from a form's `payload`.
  messageAction,

  /// An element in a message's blocks used, from a form's `payload`.
  blockActions;

  static _PayloadType? of(Map<String, Object?> payload) => switch (payload) {
    {'type': 'url_verification'} => urlVerification,
    {'type': 'event_callback'} => eventCallback,
    {'type': 'message_action'} => messageAction,
    {'type': 'block_actions'} => blockActions,
    {'command': String _} => command,
    _ => null,
  };
}

/// A form body's fields: `&`-separated `name=value`, `+` for a space,
/// `%XX` for a byte, the bytes UTF-8. Null for a body that isn't one, or that
/// names a field twice: with a later field winning, one signed body could be
/// read two ways, as a JSON key named twice could. Read by hand rather than
/// with Uri.splitQueryString,
/// which throws an Error (not an Exception) on a bad `%` or a raw character
/// above 127, and an Error ends a relay.
Map<String, String>? _formFields(Uint8List body) {
  final fields = <String, String>{};
  var start = 0;
  for (var i = 0; i <= body.length; i++) {
    if (i < body.length && body[i] != 0x26) continue; // '&'
    if (i > start) {
      final pair = Uint8List.sublistView(body, start, i);
      final eq = pair.indexOf(0x3d); // '='
      final name = _formDecode(
        eq < 0 ? pair : Uint8List.sublistView(pair, 0, eq),
      );
      final value = eq < 0
          ? ''
          : _formDecode(Uint8List.sublistView(pair, eq + 1));
      if (name == null || value == null || fields.containsKey(name)) {
        return null;
      }
      fields[name] = value;
    }
    start = i + 1;
  }
  return fields;
}

/// One form component, decoded; null for a bad `%` or bytes not UTF-8.
String? _formDecode(Uint8List encoded) {
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < encoded.length; i++) {
    final b = encoded[i];
    if (b == 0x2b) {
      out.addByte(0x20); // '+' is a space
    } else if (b == 0x25) {
      if (i + 2 >= encoded.length) return null;
      final hi = _hexDigit(encoded[i + 1]);
      final lo = _hexDigit(encoded[i + 2]);
      if (hi == null || lo == null) return null;
      out.addByte(hi << 4 | lo);
      i += 2;
    } else {
      out.addByte(b);
    }
  }
  try {
    return utf8.decode(out.takeBytes());
  } on FormatException {
    return null;
  }
}

int? _hexDigit(int c) => switch (c) {
  >= 0x30 && <= 0x39 => c - 0x30,
  >= 0x41 && <= 0x46 => c - 0x37,
  >= 0x61 && <= 0x66 => c - 0x57,
  _ => null,
};

/// [map]'s [key] when it is a non-empty string, otherwise null.
String? _nonEmpty(Map<Object?, Object?> map, String key) => switch (map[key]) {
  final String value when value.isNotEmpty => value,
  _ => null,
};

/// `team_id`, else `team.id`, else, for an interaction from an org-wide
/// install, whose `team` is null, `user.team_id`.
String? _teamIdOf(Map<String, Object?> payload) =>
    _nonEmpty(payload, 'team_id') ??
    switch (payload) {
      {'team': final Map<Object?, Object?> team} => _nonEmpty(team, 'id'),
      _ => null,
    } ??
    switch (payload) {
      {'user': final Map<Object?, Object?> user} => _nonEmpty(user, 'team_id'),
      _ => null,
    };

/// The first authorization's `user_id`. Slack sends one authorization per
/// delivery; the full list is fetched from `apps.event.authorizations.list`.
String? _deliveredForUserOf(Map<String, Object?> payload) => switch (payload) {
  {'authorizations': [final Map<Object?, Object?> first, ...]} => _nonEmpty(
    first,
    'user_id',
  ),
  _ => null,
};

SlackDelivery _event(
  Map<String, Object?> payload,
  String team,
  String? enterprise,
) {
  final event = JsonObject.parse(payload['event'])?.asUncheckedMap();
  if (event == null) {
    return const SlackMalformed('event_callback has no event object');
  }
  final type = switch (event) {
    {'type': final String wire} => SlackEventType.parse(wire),
    _ => null,
  };
  final deliveredForUser = _deliveredForUserOf(payload);
  switch (type) {
    case null:
      return SlackNotCovered(team, 'event type "${event['type']}"');
    case SlackEventType.reactionAdded || SlackEventType.reactionRemoved:
      return _reaction(event, type, team, enterprise, deliveredForUser);
    case SlackEventType.appMention || SlackEventType.message:
      break;
  }
  final channel = _nonEmpty(event, 'channel');
  if (channel == null) return const SlackMalformed('event missing channel');
  switch (event) {
    case {'subtype': 'message_changed'}:
      return _edited(event, team, channel, enterprise, deliveredForUser);
    case {'subtype': 'message_deleted'}:
      return _deleted(event, team, channel, enterprise, deliveredForUser);
  }
  final ts = _nonEmpty(event, 'ts');
  final threadTs = _nonEmpty(event, 'thread_ts');
  // The conversation anchor: thread_ts when the event is already in a
  // thread, the message's own ts when it is top-level and will seed one.
  final anchor = threadTs ?? ts;
  if (anchor == null) {
    return const SlackMalformed('event missing ts and thread_ts');
  }
  return SlackDeliveredEvent(
    SlackMessage(
      workspace: team,
      channel: channel,
      threadTs: anchor,
      enterprise: enterprise,
      deliveredForUser: deliveredForUser,
      mention: type == SlackEventType.appMention,
      user: switch (event) {
        {'user': final String user} => user,
        _ => null,
      },
      botId: _nonEmpty(event, 'bot_id'),
      channelType: switch (event) {
        {'channel_type': final String wire} => SlackChannelType.parse(wire),
        _ => null,
      },
      text: switch (event) {
        {'text': final String text} => text,
        _ => null,
      },
      eventTs: ts,
      subtype: switch (event) {
        {'subtype': final String wire} => SlackMessageSubtype.parse(wire),
        _ => null,
      },
      rawThreadTs: threadTs,
      rawEvent: event,
    ),
  );
}

SlackChannelType? _channelTypeOf(Map<String, Object?> event) => switch (event) {
  {'channel_type': final String wire} => SlackChannelType.parse(wire),
  _ => null,
};

String? _stringOf(Map<Object?, Object?> map, String key) => switch (map[key]) {
  final String value => value,
  _ => null,
};

/// A `message_changed`, read from the message it nests: the outer event has
/// only the channel and the time of the edit.
SlackDelivery _edited(
  Map<String, Object?> event,
  String team,
  String channel,
  String? enterprise,
  String? deliveredForUser,
) {
  final Map<Object?, Object?> message;
  switch (event) {
    case {'message': final Map<Object?, Object?> m}:
      message = m;
    default:
      return const SlackMalformed('message_changed has no message object');
  }
  final messageTs = _nonEmpty(message, 'ts');
  final edited = switch (message) {
    {'edited': final Map<Object?, Object?> e} => e,
    _ => const <Object?, Object?>{},
  };
  final editTs = _nonEmpty(edited, 'ts') ?? _nonEmpty(event, 'ts');
  if (messageTs == null || editTs == null) {
    return const SlackMalformed('message_changed missing message.ts or ts');
  }
  final threadTs = _nonEmpty(message, 'thread_ts');
  return SlackDeliveredEvent(
    SlackMessageEdited(
      workspace: team,
      channel: channel,
      enterprise: enterprise,
      deliveredForUser: deliveredForUser,
      threadTs: threadTs ?? messageTs,
      rawThreadTs: threadTs,
      messageTs: messageTs,
      editTs: editTs,
      author: _nonEmpty(message, 'user'),
      botId: _nonEmpty(message, 'bot_id'),
      editedBy: _nonEmpty(edited, 'user'),
      channelType: _channelTypeOf(event),
      text: _stringOf(message, 'text'),
      previousText: switch (event) {
        {'previous_message': final Map<Object?, Object?> p} => _stringOf(
          p,
          'text',
        ),
        _ => null,
      },
      rawEvent: event,
    ),
  );
}

/// A `message_deleted`: `deleted_ts` names the message, and only a
/// `previous_message`, which Slack doesn't document, places it in a thread.
SlackDelivery _deleted(
  Map<String, Object?> event,
  String team,
  String channel,
  String? enterprise,
  String? deliveredForUser,
) {
  final deletedTs = _nonEmpty(event, 'deleted_ts');
  final deletionTs = _nonEmpty(event, 'ts');
  if (deletedTs == null || deletionTs == null) {
    return const SlackMalformed('message_deleted missing deleted_ts or ts');
  }
  final previous = switch (event) {
    {'previous_message': final Map<Object?, Object?> p} => p,
    _ => null,
  };
  return SlackDeliveredEvent(
    SlackMessageDeleted(
      workspace: team,
      channel: channel,
      enterprise: enterprise,
      deliveredForUser: deliveredForUser,
      deletedTs: deletedTs,
      deletionTs: deletionTs,
      threadTs: switch (previous) {
        null => null,
        final p => _nonEmpty(p, 'thread_ts') ?? deletedTs,
      },
      previousAuthor: switch (previous) {
        null => null,
        final p => _nonEmpty(p, 'user'),
      },
      previousText: switch (previous) {
        null => null,
        final p => _stringOf(p, 'text'),
      },
      channelType: _channelTypeOf(event),
      rawEvent: event,
    ),
  );
}

/// Reaction events put the target under `event.item` and carry no
/// `thread_ts`: placing one needs a lookup by `(channel, targetTs)`, which
/// is the consumer's.
SlackDelivery _reaction(
  Map<String, Object?> event,
  SlackEventType type,
  String team,
  String? enterprise,
  String? deliveredForUser,
) {
  final Map<Object?, Object?> item;
  switch (event) {
    case {'item': final Map<Object?, Object?> i}:
      item = i;
    default:
      return const SlackMalformed('reaction event missing item');
  }
  // Only message reactions are covered; `file`/`file_comment` items are not.
  final onMessage = switch (item) {
    {'type': 'message'} => true,
    _ => false,
  };
  if (!onMessage) {
    return SlackNotCovered(
      team,
      'reaction on non-message item "${item['type']}"',
    );
  }
  final channel = _nonEmpty(item, 'channel');
  if (channel == null) {
    return const SlackMalformed('reaction item missing channel or ts');
  }
  if (event case {
    'user': final String user,
    'reaction': final String reaction,
    'event_ts': final String eventTs,
  }) {
    if (item case {'ts': final String targetTs}) {
      return SlackDeliveredEvent(
        type == SlackEventType.reactionAdded
            ? SlackReactionAdded(
                workspace: team,
                channel: channel,
                enterprise: enterprise,
                deliveredForUser: deliveredForUser,
                user: user,
                reaction: reaction,
                targetTs: targetTs,
                eventTs: eventTs,
                rawEvent: event,
              )
            : SlackReactionRemoved(
                workspace: team,
                channel: channel,
                enterprise: enterprise,
                deliveredForUser: deliveredForUser,
                user: user,
                reaction: reaction,
                targetTs: targetTs,
                eventTs: eventTs,
                rawEvent: event,
              ),
      );
    }
    return const SlackMalformed('reaction item missing channel or ts');
  }
  return const SlackMalformed(
    'reaction event missing user, reaction or event_ts',
  );
}

SlackDelivery _command(
  Map<String, Object?> payload,
  String team,
  String? enterprise,
) {
  final command = _nonEmpty(payload, 'command');
  final channel = _nonEmpty(payload, 'channel_id');
  final user = switch (payload) {
    {'user_id': final String user} => user,
    _ => null,
  };
  if (command == null || channel == null || user == null) {
    return const SlackMalformed(
      'command missing command, channel_id or user_id',
    );
  }
  final responseUrl = _optionalResponseUrl(payload);
  if (responseUrl == null) {
    return const SlackMalformed('command $_responseUrlNotSlacks');
  }
  return SlackDeliveredEvent(
    SlackCommand(
      workspace: team,
      channel: channel,
      enterprise: enterprise,
      user: user,
      command: command,
      // Present only when Slack passes it; absent for a top-level command.
      threadTs: _nonEmpty(payload, 'thread_ts'),
      text: switch (payload) {
        {'text': final String text} => text,
        _ => '',
      },
      triggerId: _nonEmpty(payload, 'trigger_id'),
      responseUrl: responseUrl.url,
    ),
  );
}

/// [payload]'s `response_url` where it may be absent: `url` null when it is
/// absent, null or empty, as outside a message. Null, refused, when it is a
/// URL that is not Slack's.
({SlackResponseUrl? url})? _optionalResponseUrl(Map<String, Object?> payload) {
  final wire = _nonEmpty(payload, 'response_url');
  if (wire == null) return (url: null);
  final url = SlackResponseUrl.parse(wire);
  return url == null ? null : (url: url);
}

/// [map]'s [key] when it is a map, otherwise null.
Map<Object?, Object?>? _mapOf(Map<Object?, Object?> map, String key) =>
    switch (map[key]) {
      final Map<Object?, Object?> value => value,
      _ => null,
    };

/// `user.id`: an interaction's user is an object, not a string.
String? _interactionUserOf(Map<String, Object?> payload) => switch (payload) {
  {'user': final Map<Object?, Object?> user} => _nonEmpty(user, 'id'),
  _ => null,
};

/// A `message_action`: the message is under `message`, the channel under
/// `channel.id`.
SlackDelivery _shortcut(
  Map<String, Object?> payload,
  String team,
  String? enterprise,
) {
  final user = _interactionUserOf(payload);
  final callbackId = _nonEmpty(payload, 'callback_id');
  final responseUrl = _nonEmpty(payload, 'response_url');
  final channelObject = _mapOf(payload, 'channel');
  final channel = channelObject == null ? null : _nonEmpty(channelObject, 'id');
  final message = _mapOf(payload, 'message');
  final messageTs =
      (message == null ? null : _nonEmpty(message, 'ts')) ??
      _nonEmpty(payload, 'message_ts');
  if (user == null ||
      callbackId == null ||
      responseUrl == null ||
      channel == null ||
      messageTs == null) {
    return const SlackMalformed(
      'message_action missing user.id, callback_id, response_url, '
      'channel.id or message.ts',
    );
  }
  final parsedResponseUrl = SlackResponseUrl.parse(responseUrl);
  if (parsedResponseUrl == null) {
    return const SlackMalformed('message_action $_responseUrlNotSlacks');
  }
  final threadTs = message == null ? null : _nonEmpty(message, 'thread_ts');
  return SlackDeliveredInteraction(
    SlackMessageShortcut(
      workspace: team,
      enterprise: enterprise,
      user: user,
      callbackId: callbackId,
      channel: channel,
      messageTs: messageTs,
      threadTs: threadTs ?? messageTs,
      rawThreadTs: threadTs,
      messageAuthor: message == null ? null : _nonEmpty(message, 'user'),
      messageText: message == null ? null : _stringOf(message, 'text'),
      responseUrl: parsedResponseUrl,
    ),
  );
}

/// A `block_actions`: what was used is under `actions`, the message holding
/// it under `container`, and `message` when Slack sends it.
SlackDelivery _blockActions(
  Map<String, Object?> payload,
  String team,
  String? enterprise,
) {
  final user = _interactionUserOf(payload);
  if (user == null) {
    return const SlackMalformed('block_actions missing user.id');
  }
  final List<Object?> wireActions;
  switch (payload) {
    case {'actions': final List<Object?> a} when a.isNotEmpty:
      wireActions = a;
    default:
      return const SlackMalformed('block_actions has no actions');
  }
  final actions = <SlackBlockAction>[];
  for (final wire in wireActions) {
    switch (_blockAction(wire)) {
      case _ActionRead(:final action):
        actions.add(action);
      case _ActionUnreadable(:final reason):
        return SlackMalformed('block_actions action $reason');
    }
  }
  final responseUrl = _optionalResponseUrl(payload);
  if (responseUrl == null) {
    return const SlackMalformed('block_actions $_responseUrlNotSlacks');
  }
  final container = _mapOf(payload, 'container') ?? const {};
  final channelObject = _mapOf(payload, 'channel');
  final message = _mapOf(payload, 'message');
  return SlackDeliveredInteraction(
    SlackBlockActions(
      workspace: team,
      enterprise: enterprise,
      user: user,
      actions: actions,
      channel:
          (channelObject == null ? null : _nonEmpty(channelObject, 'id')) ??
          _nonEmpty(container, 'channel_id'),
      containerMessageTs: _nonEmpty(container, 'message_ts'),
      isEphemeral: switch (container) {
        {'is_ephemeral': true} => true,
        _ => false,
      },
      threadTs: message == null ? null : _nonEmpty(message, 'thread_ts'),
      responseUrl: responseUrl.url,
    ),
  );
}

const _responseUrlNotSlacks =
    'response_url is not an https URL on hooks.slack.com';

/// One of `actions` read, or why it couldn't be.
sealed class _BlockActionRead {
  const _BlockActionRead();
}

final class _ActionRead extends _BlockActionRead {
  const _ActionRead(this.action);
  final SlackBlockAction action;
}

final class _ActionUnreadable extends _BlockActionRead {
  const _ActionUnreadable(this.reason);
  final String reason;
}

_BlockActionRead _blockAction(Object? wire) {
  if (wire is! Map<Object?, Object?>) {
    return const _ActionUnreadable('is not an object');
  }
  final actionId = _nonEmpty(wire, 'action_id');
  final blockId = _nonEmpty(wire, 'block_id');
  final type = _nonEmpty(wire, 'type');
  if (actionId == null || blockId == null || type == null) {
    return const _ActionUnreadable('missing action_id, block_id or type');
  }
  final actionTs = _nonEmpty(wire, 'action_ts');
  final action = _blockActionOf(wire, actionId, blockId, type, actionTs);
  return action == null
      ? const _ActionUnreadable(
          'selected_option is not null or an object with a string value',
        )
      : _ActionRead(action);
}

/// The case for [action], or null for a `selected_option` that is neither
/// null nor an option with a value.
SlackBlockAction? _blockActionOf(
  Map<Object?, Object?> action,
  String actionId,
  String blockId,
  String type,
  String? actionTs,
) {
  switch (action) {
    // A select or radio group: the pick, or null when it was cleared.
    case {'selected_option': null}:
      return SlackOptionCleared(
        actionId: actionId,
        blockId: blockId,
        actionTs: actionTs,
      );
    case {'selected_option': final Map<Object?, Object?> option}:
      final value = _stringOf(option, 'value');
      if (value == null) return null;
      return SlackOptionChosen(
        actionId: actionId,
        blockId: blockId,
        actionTs: actionTs,
        value: value,
        text: switch (option) {
          {'text': final Map<Object?, Object?> t} => _stringOf(t, 'text'),
          _ => null,
        },
      );
    case {'selected_option': _}:
      return null;
    case {'type': 'button'}:
      return SlackButtonClicked(
        actionId: actionId,
        blockId: blockId,
        actionTs: actionTs,
        value: _stringOf(action, 'value'),
      );
  }
  return SlackBlockActionNotCovered(
    actionId: actionId,
    blockId: blockId,
    actionTs: actionTs,
    type: type,
  );
}
