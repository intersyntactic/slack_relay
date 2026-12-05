/// Slack's ids and timestamps, each its own type so one can't be passed
/// where another belongs: a channel where a user goes, a bot id where a
/// user id goes. Each keeps the exact characters Slack sent, which
/// [Object.toString] returns, and two are equal only when they are the same
/// type with the same characters.
///
/// Every one is opaque: Slack documents no format for them and says not to
/// assume one, so any non-empty text is valid. A format guessed here would
/// refuse a real delivery the day Slack issued an id outside it.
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

/// A workspace's team id, such as `T0123ABCD`.
final class SlackWorkspaceId extends _SlackWireText {
  const SlackWorkspaceId._(super.wire);

  /// [s] as a team id, or null when it is empty.
  static SlackWorkspaceId? parse(String s) =>
      s.isEmpty ? null : SlackWorkspaceId._(s);
}

/// An Enterprise Grid org's id.
final class SlackEnterpriseId extends _SlackWireText {
  const SlackEnterpriseId._(super.wire);

  /// [s] as an org id, or null when it is empty.
  static SlackEnterpriseId? parse(String s) =>
      s.isEmpty ? null : SlackEnterpriseId._(s);
}

/// A conversation's id: a channel, a private channel or a direct message.
final class SlackChannelId extends _SlackWireText {
  const SlackChannelId._(super.wire);

  /// [s] as a channel id, or null when it is empty.
  static SlackChannelId? parse(String s) =>
      s.isEmpty ? null : SlackChannelId._(s);
}

/// A user's id, a bot user's included.
final class SlackUserId extends _SlackWireText {
  const SlackUserId._(super.wire);

  /// [s] as a user id, or null when it is empty.
  static SlackUserId? parse(String s) => s.isEmpty ? null : SlackUserId._(s);
}

/// A bot's `bot_id`, which is not the id of its bot user.
final class SlackBotId extends _SlackWireText {
  const SlackBotId._(super.wire);

  /// [s] as a bot id, or null when it is empty.
  static SlackBotId? parse(String s) => s.isEmpty ? null : SlackBotId._(s);
}

/// A `ts`, such as `1355517523.000005`: when something happened, and, for a
/// message, its id within its channel. Never a number: Slack matches the
/// characters, so `1.10` and `1.1` are different.
final class SlackTs extends _SlackWireText {
  const SlackTs._(super.wire);

  /// [s] as a ts, or null when it is empty.
  static SlackTs? parse(String s) => s.isEmpty ? null : SlackTs._(s);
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

/// A slash command's name as Slack sends it, `/` included, such as
/// `/deploy`.
final class SlackCommandName extends _SlackWireText {
  const SlackCommandName._(super.wire);

  /// [s] as a command name, or null when it is empty.
  static SlackCommandName? parse(String s) =>
      s.isEmpty ? null : SlackCommandName._(s);
}

/// A reaction's emoji name as Slack sends it, without colons, such as `+1`
/// or `thumbsup::skin-tone-2`.
final class SlackReactionName extends _SlackWireText {
  const SlackReactionName._(super.wire);

  /// [s] as an emoji name, or null when it is empty.
  static SlackReactionName? parse(String s) =>
      s.isEmpty ? null : SlackReactionName._(s);
}

/// A block element's `type` as Slack named it, such as `datepicker`: kept
/// for an element no `SlackBlockAction` case covers.
final class SlackBlockElementType extends _SlackWireText {
  const SlackBlockElementType._(super.wire);

  /// A `button`, which `SlackButtonClicked` covers.
  static const button = SlackBlockElementType._('button');

  /// [s] as an element type, or null when it is empty.
  static SlackBlockElementType? parse(String s) =>
      s.isEmpty ? null : SlackBlockElementType._(s);
}
