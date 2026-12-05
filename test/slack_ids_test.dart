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
  group('ids Slack issues', () {
    test('are upper-case letters and digits', () {
      expect(
        SlackWorkspaceId.parse('T0123ABCD'),
        wire<SlackWorkspaceId>('T0123ABCD'),
      );
      expect(SlackEnterpriseId.parse('E1'), wire<SlackEnterpriseId>('E1'));
      expect(SlackChannelId.parse('C1'), wire<SlackChannelId>('C1'));
      expect(SlackUserId.parse('W1'), wire<SlackUserId>('W1'));
      expect(SlackBotId.parse('B1'), wire<SlackBotId>('B1'));
      for (final bad in ['', 'c1', 'C 1', 'C-1', ' C1', 'C1\n']) {
        expect(SlackChannelId.parse(bad), isNull, reason: jsonEncode(bad));
      }
    });

    test('the same characters in two types are not equal', () {
      final channel = SlackChannelId.parse('C1')!;
      final user = SlackUserId.parse('C1')!;
      expect(channel == SlackChannelId.parse('C1'), isTrue);
      expect(channel.hashCode, SlackChannelId.parse('C1').hashCode);
      expect(channel as Object == user, isFalse);
      expect('$channel', '$user');
    });
  });

  group('a ts', () {
    test('is digits, a dot and digits, kept as sent', () {
      expect(
        SlackTs.parse('1355517523.000005'),
        wire<SlackTs>('1355517523.000005'),
      );
      // Trailing zeros are characters Slack matches, not a number's.
      expect(SlackTs.parse('1.10') == SlackTs.parse('1.1'), isFalse);
      for (final bad in ['', '1', '1.', '.1', '1.1.1', '1e3.1', '-1.1']) {
        expect(SlackTs.parse(bad), isNull, reason: bad);
      }
    });
  });

  group('names', () {
    test('a command starts with / and holds no space', () {
      expect(
        SlackCommandName.parse('/deploy'),
        wire<SlackCommandName>('/deploy'),
      );
      for (final bad in ['', '/', 'deploy', '/de ploy']) {
        expect(SlackCommandName.parse(bad), isNull, reason: bad);
      }
    });

    test('a reaction has no colons around it and no space', () {
      for (final good in ['+1', 'x', 'thumbsup::skin-tone-2']) {
        expect(SlackReactionName.parse(good), wire<SlackReactionName>(good));
      }
      for (final bad in ['', ':+1:', ':x', 'x:', 'thumbs up']) {
        expect(SlackReactionName.parse(bad), isNull, reason: bad);
      }
    });

    test('app-set ids are any non-empty text', () {
      expect(
        SlackActionId.parse('pick colour'),
        wire<SlackActionId>('pick colour'),
      );
      expect(SlackBlockId.parse('a1B='), wire<SlackBlockId>('a1B='));
      expect(SlackCallbackId.parse(''), isNull);
      expect(SlackActionId.parse(''), isNull);
      expect(SlackBlockId.parse(''), isNull);
      expect(SlackTriggerId.parse(''), isNull);
      expect(SlackBlockElementType.parse(''), isNull);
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
    test('with an id present but not Slack\'s is malformed', () {
      expect(readSlackDelivery(message({'user': 'u1'})), malformedAt('user'));
      expect(
        readSlackDelivery(message({'bot_id': 'b 1'})),
        malformedAt('bot_id'),
      );
      expect(
        readSlackDelivery(message({'channel': 'c1'})),
        malformedAt('channel'),
      );
    });

    test('with a thread_ts present but not a ts is malformed, never a new '
        'thread', () {
      expect(
        readSlackDelivery(message({'thread_ts': 'yesterday'})),
        malformedAt('thread_ts'),
      );
    });

    test('with an id or ts present but not a string is malformed, never '
        'absent', () {
      expect(
        readSlackDelivery(message({'thread_ts': 1355517523.000005})),
        malformedAt('thread_ts'),
      );
      expect(readSlackDelivery(message({'user': 42})), malformedAt('user'));
      expect(
        readSlackDelivery(message({'bot_id': <String, Object?>{}})),
        malformedAt('bot_id'),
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

    test('with a team id not Slack\'s is malformed', () {
      final bytes = utf8.encode(
        jsonEncode({
          'type': 'event_callback',
          'team_id': 't1',
          'event': {'type': 'message', 'channel': 'C1', 'ts': '1.1'},
        }),
      );
      expect(readSlackDelivery(bytes), malformedAt('team_id'));
    });
  });
}
