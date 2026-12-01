/// Where Slack lets an app reply to a command or an interaction.
library;

/// Where a reply to a slash command or an interaction can go: Slack's
/// `response_url`, an https URL on `hooks.slack.com`. Up to 5 replies within
/// 30 minutes, ephemeral unless sent `in_channel`. Only Slack's host parses,
/// so a sender handed one can't be pointed anywhere else. The path is not
/// checked: Slack's docs fix no form for it, and their examples use
/// `/actions/`, `/app-actions/`, `/app/`, `/commands/` and `/services/`.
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
