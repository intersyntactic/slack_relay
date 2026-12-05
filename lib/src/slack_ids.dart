/// Slack's ids and timestamps, each its own type so one can't be passed
/// where another belongs: a channel where a user goes, a bot id where a
/// user id goes. Each keeps the exact characters Slack sent, which
/// [Object.toString] returns, and two are equal only when they are the same
/// type with the same characters.
library;

/// The characters of one id, and equality by type and characters.
abstract base class _SlackWireText {
  const _SlackWireText(this._wire);

  final String _wire;

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType &&
      other is _SlackWireText &&
      other._wire == _wire;

  @override
  int get hashCode => Object.hash(runtimeType, _wire);

  /// The characters exactly as Slack sent them.
  @override
  String toString() => _wire;
}

/// An id Slack issues: upper-case letters and digits, such as `T0123ABCD`.
final _issuedId = RegExp(r'^[A-Z0-9]+$');

/// A timestamp Slack uses as a message's id: whole seconds, a dot, then
/// more digits, such as `1355517523.000005`.
final _ts = RegExp(r'^[0-9]+\.[0-9]+$');

/// A workspace's team id.
final class SlackWorkspaceId extends _SlackWireText {
  const SlackWorkspaceId._(super.wire);

  /// [s] as a team id, or null when it is not one Slack issues.
  static SlackWorkspaceId? parse(String s) =>
      _issuedId.hasMatch(s) ? SlackWorkspaceId._(s) : null;
}

/// An Enterprise Grid org's id.
final class SlackEnterpriseId extends _SlackWireText {
  const SlackEnterpriseId._(super.wire);

  /// [s] as an org id, or null when it is not one Slack issues.
  static SlackEnterpriseId? parse(String s) =>
      _issuedId.hasMatch(s) ? SlackEnterpriseId._(s) : null;
}

/// A conversation's id: a channel, a private channel or a direct message.
final class SlackChannelId extends _SlackWireText {
  const SlackChannelId._(super.wire);

  /// [s] as a channel id, or null when it is not one Slack issues.
  static SlackChannelId? parse(String s) =>
      _issuedId.hasMatch(s) ? SlackChannelId._(s) : null;
}

/// A user's id, a bot user's included.
final class SlackUserId extends _SlackWireText {
  const SlackUserId._(super.wire);

  /// [s] as a user id, or null when it is not one Slack issues.
  static SlackUserId? parse(String s) =>
      _issuedId.hasMatch(s) ? SlackUserId._(s) : null;
}

/// A bot's `bot_id`, which is not the id of its bot user.
final class SlackBotId extends _SlackWireText {
  const SlackBotId._(super.wire);

  /// [s] as a bot id, or null when it is not one Slack issues.
  static SlackBotId? parse(String s) =>
      _issuedId.hasMatch(s) ? SlackBotId._(s) : null;
}

/// A `ts`: when something happened, and, for a message, its id within its
/// channel. Never a number: Slack matches the characters.
final class SlackTs extends _SlackWireText {
  const SlackTs._(super.wire);

  /// [s] as a ts, or null when it is not digits, a dot and digits.
  static SlackTs? parse(String s) => _ts.hasMatch(s) ? SlackTs._(s) : null;
}

/// A shortcut's `callback_id`, as configured on the app.
final class SlackCallbackId extends _SlackWireText {
  const SlackCallbackId._(super.wire);

  /// [s] as a callback id, or null when it is empty.
  static SlackCallbackId? parse(String s) =>
      s.isEmpty ? null : SlackCallbackId._(s);
}

/// A block element's `action_id`, as the app set it.
final class SlackActionId extends _SlackWireText {
  const SlackActionId._(super.wire);

  /// [s] as an action id, or null when it is empty.
  static SlackActionId? parse(String s) =>
      s.isEmpty ? null : SlackActionId._(s);
}

/// A block's `block_id`, as the app set it or Slack made one up.
final class SlackBlockId extends _SlackWireText {
  const SlackBlockId._(super.wire);

  /// [s] as a block id, or null when it is empty.
  static SlackBlockId? parse(String s) => s.isEmpty ? null : SlackBlockId._(s);
}

/// A `trigger_id`, which lets the app open a modal for a few seconds.
final class SlackTriggerId extends _SlackWireText {
  const SlackTriggerId._(super.wire);

  /// [s] as a trigger id, or null when it is empty.
  static SlackTriggerId? parse(String s) =>
      s.isEmpty ? null : SlackTriggerId._(s);
}

/// A slash command's name, `/` included, such as `/deploy`.
final class SlackCommandName extends _SlackWireText {
  const SlackCommandName._(super.wire);

  /// [s] as a command name, or null when it doesn't start with `/` or
  /// holds a space.
  static SlackCommandName? parse(String s) =>
      _commandName.hasMatch(s) ? SlackCommandName._(s) : null;

  static final _commandName = RegExp(r'^/\S+$');
}

/// A reaction's emoji name, without the colons around it, such as `+1` or
/// `thumbsup::skin-tone-2`.
final class SlackReactionName extends _SlackWireText {
  const SlackReactionName._(super.wire);

  /// [s] as an emoji name, or null when it is empty, holds a space, or
  /// starts or ends with a colon.
  static SlackReactionName? parse(String s) =>
      _reactionName.hasMatch(s) ? SlackReactionName._(s) : null;

  static final _reactionName = RegExp(r'^[^\s:](?:\S*[^\s:])?$');
}

/// A block element's `type` as Slack named it, such as `datepicker`: kept
/// for an element no `SlackBlockAction` case covers.
final class SlackBlockElementType extends _SlackWireText {
  const SlackBlockElementType._(super.wire);

  /// [s] as an element type, or null when it is empty.
  static SlackBlockElementType? parse(String s) =>
      s.isEmpty ? null : SlackBlockElementType._(s);
}
