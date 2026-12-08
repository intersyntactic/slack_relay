import 'dart:convert';
import 'dart:typed_data';

import 'package:is_slack_relay/is_slack_relay.dart';
import 'package:test/test.dart';

import 'wire_matcher.dart';

Uint8List message(Map<String, Object?> fields) => utf8.encode(
  jsonEncode({
    'type': 'event_callback',
    'team_id': 'T1',
    'event': {'type': 'message', 'channel': 'C1', 'ts': '1.1', ...fields},
  }),
);

Matcher malformedAt(String key) => isA<SlackMalformed>().having(
  (m) => m.reason,
  'reason',
  '$key is present but not valid',
);

void main() {
  group('ids', () {
    test('are opaque: any non-empty text, kept exactly as sent', () {
      // Slack documents no format, so none is guessed: these all pass.
      for (final wireText in ['T0123ABCD', 'c1', 'C-1', 'x y', ' C1']) {
        expect(SlackChannelId.parse(wireText), wire<SlackChannelId>(wireText));
      }
      expect(SlackWorkspaceId.parse('T1'), wire<SlackWorkspaceId>('T1'));
      expect(SlackEnterpriseId.parse('E1'), wire<SlackEnterpriseId>('E1'));
      expect(SlackUserId.parse('W1'), wire<SlackUserId>('W1'));
      expect(SlackBotId.parse('B1'), wire<SlackBotId>('B1'));
      expect(
        SlackCommandName.parse('/deploy'),
        wire<SlackCommandName>('/deploy'),
      );
      expect(SlackReactionName.parse('+1'), wire<SlackReactionName>('+1'));
      expect(
        SlackActionId.parse('pick colour'),
        wire<SlackActionId>('pick colour'),
      );
    });

    test('are never empty', () {
      expect(SlackWorkspaceId.parse(''), isNull);
      expect(SlackEnterpriseId.parse(''), isNull);
      expect(SlackChannelId.parse(''), isNull);
      expect(SlackUserId.parse(''), isNull);
      expect(SlackBotId.parse(''), isNull);
      expect(SlackTs.parse(''), isNull);
      expect(SlackCallbackId.parse(''), isNull);
      expect(SlackActionId.parse(''), isNull);
      expect(SlackBlockId.parse(''), isNull);
      expect(SlackTriggerId.parse(''), isNull);
      expect(SlackCommandName.parse(''), isNull);
      expect(SlackReactionName.parse(''), isNull);
      expect(SlackBlockElementType.parse(''), isNull);
    });

    test('the same characters in two types are not equal', () {
      final channel = SlackChannelId.parse('C1')!;
      final user = SlackUserId.parse('C1')!;
      expect(channel == SlackChannelId.parse('C1'), isTrue);
      expect(channel.hashCode, SlackChannelId.parse('C1').hashCode);
      expect(channel as Object == user, isFalse);
      expect('$channel', '$user');
    });

    test('a ts is its characters, not a number', () {
      expect(SlackTs.parse('1.10') == SlackTs.parse('1.1'), isFalse);
    });
  });

  group('the signed request timestamp', () {
    test('is digits alone, no later than the year 9999', () {
      expect(SlackRequestTimestamp.parse('1531420618')!.seconds, 1531420618);
      expect(SlackRequestTimestamp.parse('253402300799'), isNotNull);
      for (final bad in [
        '',
        '-1',
        '+1',
        ' 1',
        '1.5',
        '253402300800',
        '9' * 40,
      ]) {
        expect(SlackRequestTimestamp.parse(bad), isNull, reason: bad);
      }
    });

    test('signs its characters, not its number', () {
      final secret = SlackSigningSecret.parse('s')!;
      final padded = SlackRequestTimestamp.parse('01531420618')!;
      final plain = SlackRequestTimestamp.parse('1531420618')!;
      expect(padded.seconds, plain.seconds);
      expect(
        secret.sign(padded, const []),
        isNot(secret.sign(plain, const [])),
      );
    });
  });

  group('a delivery', () {
    test('with ids in a form never seen before is recorded as sent', () {
      // A guessed format would refuse these, and enough refusals turn
      // Slack's event subscription off for every workspace.
      final m = slackRecordedEvent(
        utf8.encode(
          jsonEncode({
            'type': 'event_callback',
            'team_id': 't-1',
            'event': {
              'type': 'message',
              'channel': 'c1',
              'user': 'u.1',
              'ts': '1',
              'thread_ts': 'thread one',
            },
          }),
        ),
      );
      expect(
        m,
        isA<SlackMessage>()
            .having(
              (m) => m.workspace,
              'workspace',
              wire<SlackWorkspaceId>('t-1'),
            )
            .having((m) => m.channel, 'channel', wire<SlackChannelId>('c1'))
            .having((m) => m.user, 'user', wire<SlackUserId>('u.1'))
            .having((m) => m.threadTs, 'threadTs', wire<SlackTs>('thread one')),
      );
    });

    test('with an id or ts present but not a string is malformed, never '
        'absent', () {
      expect(
        readSlackDelivery(message({'thread_ts': 1355517523.000005})),
        malformedAt('event.thread_ts'),
      );
      expect(
        readSlackDelivery(message({'user': 42})),
        malformedAt('event.user'),
      );
      expect(
        readSlackDelivery(message({'bot_id': <String, Object?>{}})),
        malformedAt('event.bot_id'),
      );
    });

    test('with an optional id sent as JSON null reads it as absent', () {
      final m = slackRecordedEvent(message({'thread_ts': null, 'user': null}));
      expect(
        m,
        isA<SlackMessage>()
            .having((m) => m.rawThreadTs, 'rawThreadTs', isNull)
            .having((m) => m.user, 'user', isNull),
      );
    });

    test('with an empty optional id reads it as absent', () {
      final m = slackRecordedEvent(message({'thread_ts': '', 'user': ''}));
      expect(
        m,
        isA<SlackMessage>()
            .having((m) => m.rawThreadTs, 'rawThreadTs', isNull)
            .having((m) => m.threadTs, 'threadTs', wire<SlackTs>('1.1'))
            .having((m) => m.user, 'user', isNull),
      );
    });

    test('with a team id that is not a string is malformed', () {
      final bytes = utf8.encode(
        jsonEncode({
          'type': 'event_callback',
          'team_id': 7,
          'event': {'type': 'message', 'channel': 'C1', 'ts': '1.1'},
        }),
      );
      expect(readSlackDelivery(bytes), malformedAt('team_id'));
    });
  });
}
