import 'dart:convert';
import 'dart:typed_data';

import 'package:is_slack_relay/is_slack_relay.dart';
import 'package:test/test.dart';

import 'wire_matcher.dart';

Uint8List json(Map<String, Object?> payload) =>
    utf8.encode(jsonEncode(payload));

Uint8List eventCallback(
  Map<String, Object?> event, {
  Map<String, Object?> outer = const {},
}) => json({
  'type': 'event_callback',
  'team_id': 'T1',
  'authorizations': [
    {'user_id': 'UBOT', 'is_bot': true},
  ],
  ...outer,
  'event': event,
});

SlackMessage? message(Uint8List bytes) =>
    slackRecordedEvent(bytes) as SlackMessage?;

/// A signed-looking message whose event holds [open] and [close] 100,000
/// times over, deep enough to overflow a recursive copy.
String _nested(String open, String close) =>
    '{"type":"event_callback","team_id":"T1","event":{"type":"message",'
    '"channel":"C1","ts":"1.1","x":${open * 100000}1${close * 100000}}}';

void main() {
  group('typed fields', () {
    test('a CI bot message: bot_id, channel_type, subtype, delivered for', () {
      final m = message(
        eventCallback({
          'type': 'message',
          'subtype': 'bot_message',
          'bot_id': 'BCI',
          'channel': 'C1',
          'channel_type': 'channel',
          'text': 'deployed web 1.2.3 to staging',
          'ts': '1.1',
        }),
      )!;
      expect(m.botId, wire<SlackBotId>('BCI'));
      expect(m.user, isNull);
      expect(m.subtype, SlackMessageSubtype.botMessage);
      expect(m.channelType, SlackChannelType.channel);
      expect(m.deliveredForUser, wire<SlackUserId>('UBOT'));
      expect(m.mention, isFalse);
    });

    test('a person\'s plain message has no bot_id and no subtype', () {
      final m = message(
        eventCallback({
          'type': 'message',
          'channel': 'D1',
          'channel_type': 'im',
          'user': 'U1',
          'ts': '1.1',
        }),
      )!;
      expect(m.botId, isNull);
      expect(m.subtype, isNull);
      expect(m.channelType, SlackChannelType.im);
    });

    test('app_mention carries no channel_type', () {
      final m = message(
        eventCallback({
          'type': 'app_mention',
          'channel': 'C1',
          'user': 'U1',
          'ts': '1.1',
        }),
      )!;
      expect(m.mention, isTrue);
      expect(m.channelType, isNull);
    });

    test('a subtype not named here is unnamed, still in rawEvent', () {
      final m = message(
        eventCallback({
          'type': 'message',
          'subtype': 'something_new',
          'channel': 'C1',
          'ts': '1.1',
        }),
      )!;
      expect(m.subtype, SlackMessageSubtype.unnamed);
      expect(m.rawEvent['subtype'], 'something_new');
    });

    test('a channel_type not named here is null', () {
      final m = message(
        eventCallback({
          'type': 'message',
          'channel': 'C1',
          'channel_type': 'something_new',
          'ts': '1.1',
        }),
      )!;
      expect(m.channelType, isNull);
    });

    test('enterprise_id on an Enterprise Grid delivery', () {
      final m = message(
        eventCallback(
          {'type': 'message', 'channel': 'C1', 'user': 'U1', 'ts': '1.1'},
          outer: {'enterprise_id': 'E1'},
        ),
      )!;
      expect(m.enterprise, wire<SlackEnterpriseId>('E1'));
    });

    test('no enterprise, no authorizations: both null', () {
      final m = message(
        json({
          'type': 'event_callback',
          'team_id': 'T1',
          'event': {'type': 'message', 'channel': 'C1', 'ts': '1.1'},
        }),
      )!;
      expect(m.enterprise, isNull);
      expect(m.deliveredForUser, isNull);
    });

    test('a reaction carries delivered for and enterprise', () {
      final r = slackRecordedEvent(
        eventCallback(
          {
            'type': 'reaction_added',
            'user': 'U1',
            'reaction': 'white_check_mark',
            'event_ts': '2.2',
            'item': {'type': 'message', 'channel': 'C1', 'ts': '1.1'},
          },
          outer: {'enterprise_id': 'E1'},
        ),
      ) as SlackReactionAdded?;
      expect(r?.deliveredForUser, wire<SlackUserId>('UBOT'));
      expect(r?.enterprise, wire<SlackEnterpriseId>('E1'));
    });
  });

  group('body shapes, sniffed', () {
    test('a form body is a slash command, enterprise and all', () {
      final c = slackRecordedEvent(
        utf8.encode(
          'team_id=T1&enterprise_id=E1&channel_id=C1&user_id=U1'
          '&command=%2Fmodel&text=opus',
        ),
      ) as SlackCommand?;
      expect(c?.command, wire<SlackCommandName>('/model'));
      expect(c?.text, 'opus');
      expect(c?.enterprise, wire<SlackEnterpriseId>('E1'));
      expect(c?.deliveredForUser, isNull);
    });

    test('JSON with leading whitespace is still JSON', () {
      final bytes = Uint8List.fromList([
        ...utf8.encode('  \n'),
        ...eventCallback({'type': 'message', 'channel': 'C1', 'ts': '1.1'}),
      ]);
      expect(message(bytes), isNotNull);
    });
  });

  group('form bodies', () {
    SlackCommand? command(String text) => slackRecordedEvent(
      utf8.encode('team_id=T1&channel_id=C1&user_id=U1&command=%2Fmodel&$text'),
    ) as SlackCommand?;

    // Uri.splitQueryString threw an ArgumentError, an Error, on each of these.
    for (final raw in ['café', '👋 hi', 'ẞ']) {
      test('raw non-ASCII "$raw" is read, not thrown', () {
        expect(command('text=$raw')?.text, raw);
      });
    }

    test('%XX is a byte, and the bytes are UTF-8', () {
      expect(command('text=caf%C3%A9')?.text, 'café');
      expect(command('text=%F0%9F%91%8B')?.text, '👋');
    });

    test('+ is a space, and %2B a plus', () {
      expect(command('text=a+b%2Bc')?.text, 'a b+c');
    });

    test('= after the first stays in the value', () {
      expect(command('text=a=b')?.text, 'a=b');
    });

    test('a field named twice is malformed: one body, one reading', () {
      expect(
        readSlackDelivery(
          utf8.encode(
            'team_id=T1&channel_id=C1&user_id=U1&command=%2Fx'
            '&text=first&text=second',
          ),
        ),
        isA<SlackMalformed>().having(
          (m) => m.reason,
          'reason',
          contains('names a field twice'),
        ),
      );
    });

    test(
      'a command\'s response_url is Slack\'s, or the command is refused',
      () {
        final ok = command(
          'response_url=https%3A%2F%2Fhooks.slack.com%2Fcommands%2F1%2F2',
        );
        expect(
          ok?.responseUrl.toString(),
          'https://hooks.slack.com/commands/1/2',
        );
        expect(command('text=x')?.responseUrl, isNull);
        expect(command('response_url=https%3A%2F%2Fexample.com%2Fx'), isNull);
      },
    );

    test('empty pairs and a field with no = are taken', () {
      expect(command('text=x&&flag')?.text, 'x');
    });
  });

  group('never throws', () {
    for (final (name, bytes) in [
      ('a % with one hex digit', utf8.encode('team_id=T1&text=%4')),
      ('a % in a name', utf8.encode('%zz=1&team_id=T1')),
      ('bad percent-encoding', utf8.encode('team_id=T1&text=%zz')),
      ('truncated percent', utf8.encode('team_id=%')),
      ('percent-decoded bytes not utf-8', utf8.encode('team_id=%E2%82')),
      ('not utf-8', Uint8List.fromList([0xff, 0xfe])),
      ('JSON that does not parse', utf8.encode('{"type":')),
      ('JSON not an object', utf8.encode('[1]')),
      ('JSON lists nested 100,000 deep', utf8.encode(_nested('[', ']'))),
      ('JSON objects nested 100,000 deep', utf8.encode(_nested('{"a":', '}'))),
    ]) {
      test('$name is malformed', () {
        expect(
          readSlackDelivery(Uint8List.fromList(bytes)),
          isA<SlackMalformed>(),
        );
        expect(slackRecordedEvent(Uint8List.fromList(bytes)), isNull);
      });
    }
  });

  group('JSON that jsonDecode would quietly misread', () {
    // Each is a valid message but for the one part named.
    const before = '{"type":"event_callback","team_id":"T1",';
    const event = '"event":{"type":"message","channel":"C1","ts":"1.1"';
    test('the same message without them is read', () {
      expect(
        readSlackDelivery(utf8.encode('$before$event}}')),
        isA<SlackDeliveredEvent>(),
      );
    });
    for (final (name, text) in [
      ('an outer key named twice', '$before"team_id":"T2",$event}}'),
      ('an event key named twice', '$before$event,"channel":"C2"}}'),
      (
        'a key named twice, once escaped',
        '$before"team\\u005fid":"T2",$event}}',
      ),
      ('an integer past 2^53 - 1', '$before"n":9007199254740993,$event}}'),
      ('a number too large for a double', '$before"n":1e400,$event}}'),
      (
        'a whole number written as a fraction',
        '$before"n":2.0000000000000001,$event}}',
      ),
    ]) {
      test('$name is malformed', () {
        expect(readSlackDelivery(utf8.encode(text)), isA<SlackMalformed>());
      });
    }

    test('the reason is the decoder\'s, naming nothing the sender wrote', () {
      for (final (text, cause) in [
        ('$before"team_id":"T2",$event}}', 'a key named twice'),
        ('$before"n":1e400,$event}}', 'too large for a double'),
      ]) {
        expect(
          readSlackDelivery(utf8.encode(text)),
          isA<SlackMalformed>().having(
            (m) => m.reason,
            'reason',
            allOf(
              startsWith('json body: '),
              contains(cause),
              isNot(contains('T2')),
              isNot(contains('1e400')),
            ),
          ),
        );
      }
    });
  });

  group('anchoring and the other cases', () {
    test('a reply in a thread anchors on thread_ts, keeping its own ts', () {
      final m = message(
        eventCallback({
          'type': 'app_mention',
          'channel': 'C1',
          'user': 'U1',
          'ts': '2.2',
          'thread_ts': '1.1',
        }),
      )!;
      expect(m.threadTs, wire<SlackTs>('1.1'));
      expect(m.rawThreadTs, wire<SlackTs>('1.1'));
      expect(m.eventTs, wire<SlackTs>('2.2'));
    });

    test('a top-level message anchors on its own ts', () {
      final m = message(
        eventCallback({
          'type': 'message',
          'channel': 'C1',
          'user': 'U1',
          'ts': '2.2',
        }),
      )!;
      expect(m.threadTs, wire<SlackTs>('2.2'));
      expect(m.rawThreadTs, isNull);
    });

    test('a message with neither ts nor thread_ts is malformed', () {
      expect(
        readSlackDelivery(
          eventCallback({'type': 'message', 'channel': 'C1', 'user': 'U1'}),
        ),
        isA<SlackMalformed>(),
      );
    });

    test('reaction_removed is a SlackReactionRemoved', () {
      final r = slackRecordedEvent(
        eventCallback({
          'type': 'reaction_removed',
          'user': 'U1',
          'reaction': 'x',
          'event_ts': '3.3',
          'item': {'type': 'message', 'channel': 'C1', 'ts': '1.1'},
        }),
      ) as SlackReactionRemoved?;
      expect(r?.reaction, wire<SlackReactionName>('x'));
      expect(r?.targetTs, wire<SlackTs>('1.1'));
      expect(r?.channel, wire<SlackChannelId>('C1'));
    });

    test('url_verification with no challenge is malformed', () {
      expect(
        readSlackDelivery(json({'type': 'url_verification'})),
        isA<SlackMalformed>(),
      );
      expect(
        readSlackDelivery(json({'type': 'url_verification', 'challenge': ''})),
        isA<SlackMalformed>(),
      );
    });
  });

  group('edits and deletes', () {
    // Slack's documented message_changed: no top-level user or thread_ts;
    // the message as it now stands is under `message`, keeping its own ts.
    Map<String, Object?> edit({
      Map<String, Object?> message = const {},
      Map<String, Object?>? previous,
    }) => {
      'type': 'message',
      'subtype': 'message_changed',
      'hidden': true,
      'channel': 'C1',
      'channel_type': 'channel',
      'ts': '1358878755.000001',
      'message': {
        'type': 'message',
        'user': 'U1',
        'text': 'Hello, world!',
        'ts': '1355517523.000005',
        'edited': {'user': 'U2', 'ts': '1358878755.000001'},
        ...message,
      },
      'previous_message': ?previous,
    };

    // Slack's documented message_deleted: the gone message's ts is
    // `deleted_ts`, and nothing names who deleted it.
    Map<String, Object?> delete({Map<String, Object?>? previous}) => {
      'type': 'message',
      'subtype': 'message_deleted',
      'hidden': true,
      'channel': 'C1',
      'channel_type': 'channel',
      'ts': '1358878755.000001',
      'deleted_ts': '1358878749.000002',
      'previous_message': ?previous,
    };

    SlackMessageEdited? edited(Map<String, Object?> event) =>
        slackRecordedEvent(eventCallback(event)) as SlackMessageEdited?;
    SlackMessageDeleted? deleted(Map<String, Object?> event) =>
        slackRecordedEvent(eventCallback(event)) as SlackMessageDeleted?;

    test('an edit is read from the message it holds, not the outer event', () {
      final e = edited(
        edit(previous: {'text': 'Helo', 'ts': '1355517523.000005'}),
      )!;
      expect(e.workspace, wire<SlackWorkspaceId>('T1'));
      expect(e.channel, wire<SlackChannelId>('C1'));
      expect(e.channelType, SlackChannelType.channel);
      expect(e.deliveredForUser, wire<SlackUserId>('UBOT'));
      expect(e.messageTs, wire<SlackTs>('1355517523.000005'));
      expect(e.threadTs, wire<SlackTs>('1355517523.000005'));
      expect(e.editTs, wire<SlackTs>('1358878755.000001'));
      expect(e.author, wire<SlackUserId>('U1'));
      expect(e.editedBy, wire<SlackUserId>('U2'));
      expect(e.text, 'Hello, world!');
      expect(e.previousText, 'Helo');
      expect(e.rawEvent['subtype'], 'message_changed');
    });

    test('an edit of a reply anchors on the reply\'s thread_ts', () {
      final e = edited(edit(message: {'thread_ts': '1.1'}))!;
      expect(e.threadTs, wire<SlackTs>('1.1'));
      expect(e.rawThreadTs, wire<SlackTs>('1.1'));
      expect(e.messageTs, wire<SlackTs>('1355517523.000005'));
    });

    test('an edit of a top-level message anchors on its own ts', () {
      final e = edited(edit())!;
      expect(e.threadTs, wire<SlackTs>('1355517523.000005'));
      expect(e.rawThreadTs, isNull);
    });

    test('an edit with no text (attachments only) is still read', () {
      final e = edited(edit(message: {'text': null}))!;
      expect(e.text, isNull);
      expect(e.messageTs, wire<SlackTs>('1355517523.000005'));
    });

    test('an edit with no `edited` takes its time from the outer ts', () {
      final e = edited(edit(message: {'edited': null}))!;
      expect(e.editTs, wire<SlackTs>('1358878755.000001'));
      expect(e.editedBy, isNull);
    });

    test('a bot\'s edit has a bot_id and no author', () {
      final e = edited(edit(message: {'user': null, 'bot_id': 'B1'}))!;
      expect(e.author, isNull);
      expect(e.botId, wire<SlackBotId>('B1'));
    });

    test('an edit with no message, no message.ts, or no time is malformed', () {
      expect(
        readSlackDelivery(eventCallback({...edit(), 'message': null})),
        isA<SlackMalformed>(),
      );
      expect(
        readSlackDelivery(eventCallback(edit(message: {'ts': null}))),
        isA<SlackMalformed>(),
      );
      expect(
        readSlackDelivery(
          eventCallback({
            ...edit(message: {'edited': null}),
            'ts': null,
          }),
        ),
        isA<SlackMalformed>(),
      );
    });

    test('a delete names the gone message and when it went, not who', () {
      final d = deleted(delete())!;
      expect(d.workspace, wire<SlackWorkspaceId>('T1'));
      expect(d.channel, wire<SlackChannelId>('C1'));
      expect(d.channelType, SlackChannelType.channel);
      expect(d.deletedTs, wire<SlackTs>('1358878749.000002'));
      expect(d.deletionTs, wire<SlackTs>('1358878755.000001'));
      expect(d.previousAuthor, isNull);
      expect(d.previousText, isNull);
      expect(d.rawEvent['subtype'], 'message_deleted');
    });

    test('a delete with no previous_message does not know its thread', () {
      expect(deleted(delete())!.threadTs, isNull);
    });

    test('a delete of a top-level message anchors on deleted_ts', () {
      final d = deleted(
        delete(
          previous: {'user': 'U1', 'text': 'bye', 'ts': '1358878749.000002'},
        ),
      )!;
      expect(d.threadTs, wire<SlackTs>('1358878749.000002'));
      expect(d.previousAuthor, wire<SlackUserId>('U1'));
      expect(d.previousText, 'bye');
    });

    test('a delete of a reply anchors on its thread_ts', () {
      final d = deleted(
        delete(previous: {'ts': '1358878749.000002', 'thread_ts': '1.1'}),
      )!;
      expect(d.threadTs, wire<SlackTs>('1.1'));
    });

    test('a delete with no deleted_ts or no ts is malformed', () {
      expect(
        readSlackDelivery(eventCallback({...delete(), 'deleted_ts': null})),
        isA<SlackMalformed>(),
      );
      expect(
        readSlackDelivery(eventCallback({...delete(), 'ts': null})),
        isA<SlackMalformed>(),
      );
    });
  });

  group('not events', () {
    test('url_verification is a handshake, and no event', () {
      final bytes = json({'type': 'url_verification', 'challenge': 'xyz'});
      expect(
        readSlackDelivery(bytes),
        isA<SlackHandshake>().having((h) => h.challenge, 'challenge', 'xyz'),
      );
      expect(slackRecordedEvent(bytes), isNull);
    });

    test('an event type no SlackEvent covers is not covered', () {
      expect(
        readSlackDelivery(
          eventCallback({'type': 'channel_created', 'channel': {}}),
        ),
        isA<SlackNotCovered>(),
      );
    });

    test('a reaction on a file is not covered', () {
      expect(
        readSlackDelivery(
          eventCallback({
            'type': 'reaction_added',
            'user': 'U1',
            'reaction': 'x',
            'event_ts': '2.2',
            'item': {'type': 'file', 'file': 'F1'},
          }),
        ),
        isA<SlackNotCovered>(),
      );
    });
  });

  group('a field present but not the type Slack sends', () {
    const msg = {'type': 'message', 'channel': 'C1', 'ts': '1.1'};
    const changed = {
      'type': 'message',
      'subtype': 'message_changed',
      'channel': 'C1',
      'ts': '2.2',
    };
    const deleted = {
      'type': 'message',
      'subtype': 'message_deleted',
      'channel': 'C1',
      'ts': '2.2',
      'deleted_ts': '1.1',
    };
    const reaction = {
      'type': 'reaction_added',
      'user': 'U1',
      'reaction': 'x',
      'event_ts': '2.2',
    };
    for (final (name, bytes, key) in [
      // A non-string subtype once read as a plain send.
      ('subtype', eventCallback({...msg, 'subtype': 7}), 'event.subtype'),
      ('message text', eventCallback({...msg, 'text': 1}), 'event.text'),
      (
        'channel_type',
        eventCallback({...msg, 'channel_type': 1}),
        'event.channel_type',
      ),
      ('event type', eventCallback({...msg, 'type': 5}), 'event.type'),
      (
        'event',
        json({'type': 'event_callback', 'team_id': 'T1', 'event': 'x'}),
        'event',
      ),
      ('payload type', json({'type': 5, 'team_id': 'T1'}), 'type'),
      (
        'authorizations',
        eventCallback(msg, outer: {'authorizations': 'x'}),
        'authorizations',
      ),
      (
        'team',
        json({'type': 'event_callback', 'team': 'T1', 'event': msg}),
        'team',
      ),
      (
        'enterprise',
        eventCallback(msg, outer: {'enterprise': 'E1'}),
        'enterprise',
      ),
      (
        'edited text',
        eventCallback({
          ...changed,
          'message': {'ts': '1.1', 'text': 1},
        }),
        'event.message.text',
      ),
      (
        'edited',
        eventCallback({
          ...changed,
          'message': {'ts': '1.1', 'edited': 'x'},
        }),
        'event.message.edited',
      ),
      (
        'previous text of an edit',
        eventCallback({
          ...changed,
          'message': {'ts': '1.1'},
          'previous_message': {'text': 1},
        }),
        'event.previous_message.text',
      ),
      (
        'previous message of an edit',
        eventCallback({
          ...changed,
          'message': {'ts': '1.1'},
          'previous_message': 'x',
        }),
        'event.previous_message',
      ),
      (
        'previous text of a delete',
        eventCallback({
          ...deleted,
          'previous_message': {'text': 1},
        }),
        'event.previous_message.text',
      ),
      (
        'reaction item',
        eventCallback({...reaction, 'item': 'x'}),
        'event.item',
      ),
      (
        'reaction item type',
        eventCallback({
          ...reaction,
          'item': {'type': 3, 'channel': 'C1', 'ts': '1.1'},
        }),
        'event.item.type',
      ),
      (
        'command text',
        json({
          'command': '/x',
          'team_id': 'T1',
          'channel_id': 'C1',
          'user_id': 'U1',
          'text': 5,
        }),
        'text',
      ),
      (
        'challenge',
        json({'type': 'url_verification', 'challenge': 5}),
        'challenge',
      ),
    ]) {
      test('$name is malformed, never absent', () {
        expect(
          readSlackDelivery(bytes),
          isA<SlackMalformed>().having(
            (m) => m.reason,
            'reason',
            '$key is present but not valid',
          ),
        );
      });
    }

    test('a command sent as JSON null is no command', () {
      expect(
        readSlackDelivery(json({'team_id': 'T1', 'command': null})),
        isA<SlackNotCovered>(),
      );
    });

    test('a subtype sent as JSON null is a plain send', () {
      expect(
        message(eventCallback({...msg, 'subtype': null}))!.subtype,
        isNull,
      );
    });
  });
}
