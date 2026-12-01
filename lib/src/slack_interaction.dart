/// Slack's record of one interaction with the app: a message shortcut chosen
/// from a message's menu, or an element in a message's blocks used. Like
/// [SlackEvent] it is Slack's account, with typed fields, and carries no
/// actor. Unlike one it need not happen in a channel Slack names, so it is a
/// family of its own.
library;

import 'slack_event.dart';

/// Where a reply to an interaction can go: Slack's `response_url`, an https
/// URL on `hooks.slack.com`. Up to 5 replies within 30 minutes, ephemeral
/// unless sent `in_channel`. Only Slack's host parses, so a sender handed
/// one can't be pointed anywhere else.
final class SlackResponseUrl {
  const SlackResponseUrl._(this.uri);

  /// [s] as a response URL, or null when it is not https on
  /// `hooks.slack.com`, or names a port or user.
  static SlackResponseUrl? parse(String s) {
    final uri = Uri.tryParse(s);
    if (uri == null ||
        !uri.isScheme('https') ||
        uri.host != _host ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return SlackResponseUrl._(uri);
  }

  static const _host = 'hooks.slack.com';

  final Uri uri;

  @override
  bool operator ==(Object other) =>
      other is SlackResponseUrl && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;

  @override
  String toString() => uri.toString();
}

/// One interaction payload a typed case covers.
sealed class SlackInteraction {
  const SlackInteraction({
    required this.workspace,
    required this.user,
    this.enterprise,
  });

  /// The workspace's team id: `team.id`, else `user.team_id`.
  final String workspace;

  /// The Enterprise Grid org's id, when the workspace is in one.
  final String? enterprise;

  /// Who interacted: `user.id`.
  final String user;
}

/// A `message_action`: a message shortcut chosen from a message's menu.
final class SlackMessageShortcut extends SlackInteraction {
  const SlackMessageShortcut({
    required super.workspace,
    required super.user,
    super.enterprise,
    required this.callbackId,
    required this.channel,
    required this.messageTs,
    required this.threadTs,
    this.rawThreadTs,
    this.messageAuthor,
    this.messageText,
    required this.responseUrl,
  });

  /// The shortcut's id, as configured on the app.
  final String callbackId;

  final String channel;

  /// The `ts` of the message the shortcut was chosen on.
  final String messageTs;

  /// The conversation anchor, by [SlackMessage.threadTs]'s rule:
  /// `message.thread_ts` when the message is in a thread, [messageTs] when
  /// not. Slack's docs don't show `thread_ts` on this payload, so a reply
  /// sent without it anchors on its own ts; [rawThreadTs] says which it was.
  final String threadTs;

  /// `message.thread_ts` exactly as Slack sent it; null when absent.
  final String? rawThreadTs;

  /// Who posted the message; null for a bot's.
  final String? messageAuthor;

  final String? messageText;

  /// Where a reply to the person can go.
  final SlackResponseUrl responseUrl;
}

/// A `block_actions`: an element in a message's blocks used, such as an
/// option picked from a select.
final class SlackBlockActions extends SlackInteraction {
  SlackBlockActions({
    required super.workspace,
    required super.user,
    super.enterprise,
    required Iterable<SlackBlockAction> actions,
    this.channel,
    this.containerMessageTs,
    this.isEphemeral = false,
    this.threadTs,
    this.responseUrl,
  }) : actions = List.unmodifiable(actions);

  /// What was done, in Slack's order. Usually one. A copy: changing the list
  /// it was built from changes nothing here.
  final List<SlackBlockAction> actions;

  /// `channel.id`, else `container.channel_id`; null for a block outside a
  /// message, such as the Home tab.
  final String? channel;

  /// The `ts` of the message holding the blocks: `container.message_ts`.
  final String? containerMessageTs;

  /// `container.is_ephemeral`: the message was shown only to [user].
  final bool isEphemeral;

  /// `message.thread_ts`, when Slack sends the message and it is a reply.
  /// Slack's docs don't say whether an ephemeral message is sent, so a
  /// reply that must be placed should carry its anchor in its own blocks.
  final String? threadTs;

  /// Where a reply can go; null for a block outside a message.
  final SlackResponseUrl? responseUrl;
}

/// One entry of a `block_actions` payload's `actions`.
sealed class SlackBlockAction {
  const SlackBlockAction({
    required this.actionId,
    required this.blockId,
    this.actionTs,
  });

  final String actionId;
  final String blockId;
  final String? actionTs;
}

/// An option picked in a select or radio group: `selected_option`.
final class SlackOptionChosen extends SlackBlockAction {
  const SlackOptionChosen({
    required super.actionId,
    required super.blockId,
    super.actionTs,
    required this.value,
    this.text,
  });

  /// The option's `value`, as the app set it when it built the blocks.
  final String value;

  /// The option's label, `selected_option.text.text`.
  final String? text;
}

/// A select's option cleared: `selected_option` sent as null.
final class SlackOptionCleared extends SlackBlockAction {
  const SlackOptionCleared({
    required super.actionId,
    required super.blockId,
    super.actionTs,
  });
}

/// A `button` pressed.
final class SlackButtonClicked extends SlackBlockAction {
  const SlackButtonClicked({
    required super.actionId,
    required super.blockId,
    super.actionTs,
    this.value,
  });

  /// The button's `value`, when the app set one.
  final String? value;
}

/// An element no case here covers; [type] is the element type Slack named.
final class SlackBlockActionNotCovered extends SlackBlockAction {
  const SlackBlockActionNotCovered({
    required super.actionId,
    required super.blockId,
    super.actionTs,
    required this.type,
  });

  final String type;
}
