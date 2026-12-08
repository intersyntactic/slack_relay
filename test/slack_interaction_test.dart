import 'dart:convert';
import 'dart:typed_data';

import 'package:is_slack_relay/is_slack_relay.dart';
import 'package:test/test.dart';

import 'wire_matcher.dart';

/// An interaction as Slack posts it: a form whose one field holds the JSON.
Uint8List interaction(Map<String, Object?> payload) =>
    utf8.encode('payload=${Uri.encodeQueryComponent(jsonEncode(payload))}');

Map<String, Object?> messageAction({
  Map<String, Object?> message = const {
    'type': 'message',
    'user': 'U2',
    'ts': '1700000000.000200',
    'text': 'what do you think?',
  },
  Map<String, Object?> extra = const {},
}) => {
  'type': 'message_action',
  'token': 'unused',
  'callback_id': 'choose_model',
  'trigger_id': '13345224609.738474920.8088930838d88f008e0',
  'response_url': 'https://hooks.slack.com/app/T1/1/abc',
  'team': {'id': 'T1', 'domain': 'example'},
  'channel': {'id': 'C1', 'name': 'general'},
  'user': {'id': 'U1', 'name': 'nick'},
  'message': message,
  ...extra,
};

Map<String, Object?> blockActions(
  List<Object?> actions, {
  Map<String, Object?> extra = const {},
}) => {
  'type': 'block_actions',
  'team': {'id': 'T1', 'domain': 'example'},
  'user': {'id': 'U1', 'username': 'nick', 'team_id': 'T1'},
  'api_app_id': 'A1',
  'container': {
    'type': 'message',
    'message_ts': '1700000000.000300',
    'channel_id': 'C1',
    'is_ephemeral': true,
  },
  'trigger_id': '1.2.3',
  'response_url': 'https://hooks.slack.com/actions/T1/1/def',
  'actions': actions,
  ...extra,
};

Map<String, Object?> picked(String value) => {
  'type': 'static_select',
  'action_id': 'model',
  'block_id': 'C1:1700000000.000100',
  'selected_option': {
    'text': {'type': 'plain_text', 'text': 'GPT', 'emoji': true},
    'value': value,
  },
  'action_ts': '1700000001.000100',
};

T read<T extends SlackInteraction>(Map<String, Object?> payload) =>
    slackRecordedInteraction(interaction(payload))! as T;

void main() {
  group('message shortcuts', () {
    test('a shortcut on a top-level message anchors on the message', () {
      final s = read<SlackMessageShortcut>(messageAction());
      expect(s.workspace, wire<SlackWorkspaceId>('T1'));
      expect(s.user, wire<SlackUserId>('U1'));
      expect(s.callbackId, wire<SlackCallbackId>('choose_model'));
      expect(s.channel, wire<SlackChannelId>('C1'));
      expect(s.messageTs, wire<SlackTs>('1700000000.000200'));
      expect(s.threadTs, wire<SlackTs>('1700000000.000200'));
      expect(s.rawThreadTs, isNull);
      expect(s.messageAuthor, wire<SlackUserId>('U2'));
      expect(s.messageText, 'what do you think?');
      expect(s.responseUrl.toString(), 'https://hooks.slack.com/app/T1/1/abc');
      expect(s.enterprise, isNull);
    });

    test('a shortcut on a reply anchors on its thread', () {
      final s = read<SlackMessageShortcut>(
        messageAction(
          message: {
            'type': 'message',
            'user': 'U2',
            'ts': '1700000000.000200',
            'thread_ts': '1700000000.000100',
            'text': 'a reply',
          },
        ),
      );
      expect(s.messageTs, wire<SlackTs>('1700000000.000200'));
      expect(s.threadTs, wire<SlackTs>('1700000000.000100'));
      expect(s.rawThreadTs, wire<SlackTs>('1700000000.000100'));
    });

    test('an Enterprise Grid org is read from enterprise.id', () {
      final s = read<SlackMessageShortcut>(
        messageAction(
          extra: {
            'enterprise': {'id': 'E1', 'name': 'Org'},
          },
        ),
      );
      expect(s.enterprise, wire<SlackEnterpriseId>('E1'));
    });

    test('an org-wide install sends no team: user.team_id names it', () {
      final s = read<SlackMessageShortcut>(
        messageAction(
          extra: {
            'team': null,
            'user': {'id': 'U1', 'team_id': 'T7'},
          },
        ),
      );
      expect(s.workspace, wire<SlackWorkspaceId>('T7'));
    });

    for (final missing in [
      'response_url',
      'callback_id',
      'channel',
      'user',
      'message',
    ]) {
      test('without $missing it is malformed', () {
        final payload = {...messageAction()}..remove(missing);
        expect(
          readSlackDelivery(interaction(payload)),
          isA<SlackMalformed>().having(
            (m) => m.reason,
            'reason',
            contains('message_action missing'),
          ),
        );
      });
    }

    for (final (name, url) in [
      ('http', 'http://hooks.slack.com/app/T1/1/abc'),
      ('another host', 'https://hooks.example.com/app/T1/1/abc'),
      ('a host that only ends in Slack\'s', 'https://evilhooks.slack.com/x'),
      ('a port', 'https://hooks.slack.com:8443/app/T1/1/abc'),
      ('a user', 'https://me@hooks.slack.com/app/T1/1/abc'),
      ('no URL at all', 'hooks'),
    ]) {
      test('a response_url with $name is malformed, where it is required '
          'and where it is not', () {
        expect(
          readSlackDelivery(
            interaction(
              blockActions([picked('x')], extra: {'response_url': url}),
            ),
          ),
          isA<SlackMalformed>().having(
            (m) => m.reason,
            'reason',
            contains('hooks.slack.com'),
          ),
        );
        expect(
          readSlackDelivery(
            interaction(messageAction(extra: {'response_url': url})),
          ),
          isA<SlackMalformed>().having(
            (m) => m.reason,
            'reason',
            contains('hooks.slack.com'),
          ),
        );
      });
    }

    for (final (name, wire) in [
      ('a number', 42),
      ('an object', <String, Object?>{}),
    ]) {
      test('a response_url that is $name is malformed, never "none sent"', () {
        final refused = isA<SlackMalformed>().having(
          (m) => m.reason,
          'reason',
          'response_url is present but not valid',
        );
        expect(
          readSlackDelivery(
            interaction(
              blockActions([picked('x')], extra: {'response_url': wire}),
            ),
          ),
          refused,
        );
        expect(
          readSlackDelivery(
            interaction(messageAction(extra: {'response_url': wire})),
          ),
          refused,
        );
      });
    }

    test('Slack\'s host in capitals is still Slack\'s', () {
      final s = read<SlackMessageShortcut>(
        messageAction(
          extra: {'response_url': 'https://HOOKS.slack.com/app/T1/1/abc'},
        ),
      );
      expect(s.responseUrl.uri.host, 'hooks.slack.com');
    });

    test('it is no SlackEvent', () {
      expect(slackRecordedEvent(interaction(messageAction())), isNull);
    });
  });

  group('block actions', () {
    test('an option picked in an ephemeral message', () {
      final b = read<SlackBlockActions>(blockActions([picked('gpt-5.5')]));
      expect(b.workspace, wire<SlackWorkspaceId>('T1'));
      expect(b.user, wire<SlackUserId>('U1'));
      expect(b.channel, wire<SlackChannelId>('C1'));
      expect(b.containerMessageTs, wire<SlackTs>('1700000000.000300'));
      expect(b.isEphemeral, isTrue);
      expect(b.threadTs, isNull);
      expect(
        b.responseUrl.toString(),
        'https://hooks.slack.com/actions/T1/1/def',
      );
      final a = b.actions.single as SlackOptionChosen;
      expect(a.actionId, wire<SlackActionId>('model'));
      expect(a.blockId, wire<SlackBlockId>('C1:1700000000.000100'));
      expect(a.value, 'gpt-5.5');
      expect(a.text, 'GPT');
      expect(a.actionTs, wire<SlackTs>('1700000001.000100'));
    });

    test('channel.id wins over the container\'s, and a message gives '
        'thread_ts', () {
      final b = read<SlackBlockActions>(
        blockActions(
          [picked('claude')],
          extra: {
            'channel': {'id': 'C2', 'name': 'other'},
            'message': {
              'type': 'message',
              'ts': '1700000000.000300',
              'thread_ts': '1700000000.000100',
            },
          },
        ),
      );
      expect(b.channel, wire<SlackChannelId>('C2'));
      expect(b.threadTs, wire<SlackTs>('1700000000.000100'));
    });

    test('a cleared select is a SlackOptionCleared', () {
      final b = read<SlackBlockActions>(
        blockActions([
          {
            'type': 'static_select',
            'action_id': 'model',
            'block_id': 'b',
            'selected_option': null,
          },
        ]),
      );
      expect(b.actions.single, isA<SlackOptionCleared>());
    });

    test('a button, and an element no case covers', () {
      final b = read<SlackBlockActions>(
        blockActions([
          {
            'type': 'button',
            'action_id': 'go',
            'block_id': 'b',
            'value': 'yes',
          },
          {'type': 'datepicker', 'action_id': 'when', 'block_id': 'b'},
        ]),
      );
      expect(
        b.actions.first,
        isA<SlackButtonClicked>().having((a) => a.value, 'value', 'yes'),
      );
      expect(
        b.actions.last,
        isA<SlackBlockActionNotCovered>().having(
          (a) => a.type,
          'type',
          wire<SlackBlockElementType>('datepicker'),
        ),
      );
    });

    test('a block outside a message has no channel or response_url', () {
      final payload =
          {
              ...blockActions([picked('claude')]),
            }
            ..remove('response_url')
            ..['container'] = {'type': 'view', 'view_id': 'V1'};
      final b = read<SlackBlockActions>(payload);
      expect(b.channel, isNull);
      expect(b.containerMessageTs, isNull);
      expect(b.isEphemeral, isFalse);
      expect(b.responseUrl, isNull);
    });

    for (final (name, actions, reason) in [
      ('no actions', <Object?>[], 'has no actions'),
      (
        'an action without block_id',
        [
          {'type': 'button', 'action_id': 'go'},
        ],
        'missing action_id, block_id or type',
      ),
      (
        'a picked option without a value',
        [
          {
            'type': 'static_select',
            'action_id': 'a',
            'block_id': 'b',
            'selected_option': {'text': 'x'},
          },
        ],
        'selected_option',
      ),
      (
        'a selected_option that is no object',
        [
          {
            'type': 'static_select',
            'action_id': 'a',
            'block_id': 'b',
            'selected_option': 'claude',
          },
        ],
        'selected_option',
      ),
      ('an action that is no object', ['go'], 'actions[0] is present'),
    ]) {
      test('$name is malformed, and the reason says which', () {
        expect(
          readSlackDelivery(interaction(blockActions(actions))),
          isA<SlackMalformed>().having(
            (m) => m.reason,
            'reason',
            contains(reason),
          ),
        );
      });
    }

    test('a response_url not on Slack\'s host is malformed', () {
      expect(
        readSlackDelivery(
          interaction(
            blockActions(
              [picked('claude')],
              extra: {'response_url': 'https://example.com/x'},
            ),
          ),
        ),
        isA<SlackMalformed>().having(
          (m) => m.reason,
          'reason',
          contains('hooks.slack.com'),
        ),
      );
    });

    for (final absent in [null, '']) {
      test(
        'a response_url of ${jsonEncode(absent)} is no URL, not a refusal',
        () {
          final b = read<SlackBlockActions>(
            blockActions([picked('claude')], extra: {'response_url': absent}),
          );
          expect(b.responseUrl, isNull);
        },
      );
    }

    test('its actions are a copy: changing the list built from changes '
        'nothing', () {
      final from = <SlackBlockAction>[
        SlackButtonClicked(
          actionId: SlackActionId.parse('a')!,
          blockId: SlackBlockId.parse('b')!,
        ),
      ];
      final b = SlackBlockActions(
        workspace: SlackWorkspaceId.parse('T1')!,
        user: SlackUserId.parse('U1')!,
        actions: from,
      );
      from.clear();
      expect(b.actions, hasLength(1));
      expect(() => b.actions.clear(), throwsUnsupportedError);
    });
  });

  test('a button is a click, even beside a selected_option', () {
    for (final selected in [
      null,
      {'value': 'claude'},
    ]) {
      final b = read<SlackBlockActions>(
        blockActions([
          {
            'type': 'button',
            'action_id': 'go',
            'block_id': 'b',
            'value': 'yes',
            'selected_option': selected,
          },
        ]),
      );
      expect(
        b.actions.single,
        isA<SlackButtonClicked>().having((c) => c.value, 'value', 'yes'),
      );
    }
  });

  test('an element type not covered stays not covered, even with a '
      'selected_option', () {
    for (final selected in [
      null,
      {'value': 'claude'},
    ]) {
      final b = read<SlackBlockActions>(
        blockActions([
          {
            'type': 'datepicker',
            'action_id': 'when',
            'block_id': 'b',
            'selected_option': selected,
          },
        ]),
      );
      expect(
        b.actions.single,
        isA<SlackBlockActionNotCovered>().having(
          (a) => '${a.type}',
          'type',
          'datepicker',
        ),
      );
    }
  });

  test('each option element type reads its pick', () {
    for (final type in [
      'static_select',
      'external_select',
      'radio_buttons',
      'overflow',
    ]) {
      final b = read<SlackBlockActions>(
        blockActions([
          {...picked('claude'), 'type': type},
        ]),
      );
      expect(
        b.actions.single,
        isA<SlackOptionChosen>().having((c) => c.value, 'value', 'claude'),
        reason: type,
      );
    }
  });

  group('a field present but not the type Slack sends', () {
    final button = {
      'type': 'button',
      'action_id': 'go',
      'block_id': 'b',
      'value': 5,
    };
    final pickedWithTextAsString = {
      ...picked('claude'),
      'selected_option': {'value': 'claude', 'text': 'Claude'},
    };
    final pickedWithTextOfNumber = {
      ...picked('claude'),
      'selected_option': {
        'value': 'claude',
        'text': {'type': 'plain_text', 'text': 5},
      },
    };
    for (final (name, payload, key) in [
      (
        'shortcut message text',
        messageAction(message: {'ts': '1.1', 'text': 5}),
        'message.text',
      ),
      ('shortcut message', messageAction(extra: {'message': 'x'}), 'message'),
      ('shortcut channel', messageAction(extra: {'channel': 'C1'}), 'channel'),
      ('button value', blockActions([button]), 'actions[0].value'),
      (
        'option value',
        blockActions([
          {
            ...picked('claude'),
            'selected_option': {'value': 5},
          },
        ]),
        'actions[0].selected_option.value',
      ),
      (
        'option label as a string',
        blockActions([pickedWithTextAsString]),
        'actions[0].selected_option.text',
      ),
      (
        'option label text',
        blockActions([pickedWithTextOfNumber]),
        'actions[0].selected_option.text.text',
      ),
      (
        'is_ephemeral',
        blockActions(
          [picked('claude')],
          extra: {
            'container': {'channel_id': 'C1', 'is_ephemeral': 'yes'},
          },
        ),
        'container.is_ephemeral',
      ),
      ('actions', blockActions([], extra: {'actions': 'x'}), 'actions'),
      ('user', blockActions([picked('claude')], extra: {'user': 'U1'}), 'user'),
    ]) {
      test('$name is malformed, never absent', () {
        expect(
          readSlackDelivery(interaction(payload)),
          isA<SlackMalformed>().having(
            (m) => m.reason,
            'reason',
            '$key is present but not valid',
          ),
        );
      });
    }
  });

  group('the other interactions', () {
    for (final type in [
      'shortcut',
      'view_submission',
      'view_closed',
      'block_suggestion',
      'interactive_message',
    ]) {
      test('$type is not covered, its workspace named', () {
        expect(
          readSlackDelivery(
            interaction({
              'type': type,
              'team': {'id': 'T1'},
              'user': {'id': 'U1'},
            }),
          ),
          isA<SlackNotCovered>().having(
            (n) => n.workspace,
            'workspace',
            wire<SlackWorkspaceId>('T1'),
          ),
        );
      });
    }
  });

  group('the form around it', () {
    for (final (name, body) in [
      ('a payload that is no JSON', 'payload=%7Bnot'),
      ('a payload that is a JSON array', 'payload=%5B1%5D'),
      (
        'a payload naming a key twice',
        'payload=${Uri.encodeQueryComponent('{"type":"block_actions","type":"x"}')}',
      ),
    ]) {
      test('$name is malformed', () {
        expect(
          readSlackDelivery(Uint8List.fromList(utf8.encode(body))),
          isA<SlackMalformed>(),
        );
      });
    }

    test('a payload named twice is malformed, not read as the later one', () {
      final first = Uri.encodeQueryComponent(jsonEncode(messageAction()));
      final second = Uri.encodeQueryComponent(
        jsonEncode(
          messageAction(
            extra: {
              'team': {'id': 'T2'},
            },
          ),
        ),
      );
      expect(
        readSlackDelivery(utf8.encode('payload=$first&payload=$second')),
        isA<SlackMalformed>(),
      );
    });

    test('a slash command whose text is "payload=…" is still a command', () {
      final d = readSlackDelivery(
        utf8.encode(
          'team_id=T1&channel_id=C1&user_id=U1&command=%2Fmodel'
          '&payload=%7B%7D&text=x',
        ),
      );
      expect(
        d,
        isA<SlackDeliveredEvent>().having(
          (e) => e.event,
          'event',
          isA<SlackCommand>(),
        ),
      );
    });

    test('an interaction is never read as an event, nor an event as one', () {
      expect(
        slackRecordedInteraction(
          utf8.encode(
            jsonEncode({
              'type': 'event_callback',
              'team_id': 'T1',
              'event': {'type': 'message', 'channel': 'C1', 'ts': '1.1'},
            }),
          ),
        ),
        isNull,
      );
    });
  });
}
