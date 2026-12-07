/// Slack's check of a delivery, for an is_relay [RelayServer]: the signed
/// timestamp and the HMAC over `v0:<timestamp>:<body>`, then the workspace.
///
/// There is no wake filter and no replay cache. Every authentic delivery is
/// recorded, url_verification included, and the translator decides what each
/// one means; the docking station takes each event key once.
library;

import 'dart:convert';
import 'dart:io' show stderr;
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:crypto/crypto.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEventSource;
import 'package:is_relay/is_relay.dart';

import 'slack_delivery.dart';
import 'slack_ids.dart';

/// The source Slack deliveries are recorded as: kind `slack-event`.
final slackEventSource = RelayedEventSource.parse('slack')!;

/// The path Slack's Event Subscriptions, Slash Commands and Interactivity all
/// post to.
final slackRelayPath = RelayPath.parse('/webhook/slack')!;

/// A whole request's time. Slack sends a delivery again after 3 s without
/// an answer.
const slackRelayBudget = Duration(milliseconds: 2500);

/// `x-slack-no-retry: 1` on a 413 only: bytes over the cap stay over it, so
/// a retry can only be refused again. Every other refusal Slack may retry. A
/// 401, 400 or 403 for a delivery Slack really sent means our secret, clock,
/// parse or `SLACK_TEAM_IDS` is wrong, and a retry after the fix records it.
final Map<FinalRefusalStatus, List<ResponseHeader>> slackRefusalHeaders =
    Map.unmodifiable({
      FinalRefusalStatus.payloadTooLarge: List<ResponseHeader>.unmodifiable([
        ResponseHeader.parse('x-slack-no-retry', '1')!,
      ]),
    });

/// The Slack relay: [check] on [slackRelayPath], within [slackRelayBudget],
/// with [slackRefusalHeaders], and writes bounded at 600 a minute with a
/// burst of 100 (a busy workspace's events, with room after a quiet spell).
/// The bin, the README and the tests all build it here, so none of them can
/// leave a setting out. Each relay gets its own bound: a [WriteRateBound]
/// is a token bucket, and two relays sharing one would halve each other.
RelayServer<SlackSignedHeaders> slackRelayServer({
  required SlackDeliveryCheck check,
  required LogbookSocket logbook,
  void Function(String line) log = writeLineToStderr,
}) => RelayServer(
  check: check,
  logbook: logbook,
  path: slackRelayPath,
  budget: slackRelayBudget,
  rate: WriteRateBound(perMinute: 600, burst: 100),
  refusalHeaders: slackRefusalHeaders,
  log: log,
);

/// [line] on stderr, as is_relay logs by default.
void writeLineToStderr(String line) => stderr.writeln(line);

/// The app's signing secret, from its Basic Information page. Never empty:
/// an empty one would sign anything a guesser chose.
final class SlackSigningSecret {
  const SlackSigningSecret._(this._value);

  /// [s] as a secret, or null when it is empty.
  static SlackSigningSecret? parse(String s) =>
      s.isEmpty ? null : SlackSigningSecret._(s);

  final String _value;

  /// The hex HMAC-SHA256 Slack sends after `v0=`, over `v0:<timestamp>:` and
  /// [body].
  String sign(SlackRequestTimestamp timestamp, List<int> body) {
    // Fed in two parts, so the body is never copied to sign it.
    late final Digest digest;
    Hmac(sha256, utf8.encode(_value)).startChunkedConversion(
        ChunkedConversionSink<Digest>.withCallback((d) => digest = d.single),
      )
      ..add(utf8.encode('v0:$timestamp:'))
      ..add(body)
      ..close();
    return digest.toString();
  }

  @override
  String toString() => 'SlackSigningSecret(…)';
}

/// The `x-slack-request-timestamp` a delivery is signed with: whole seconds
/// since the epoch, no later than the year 9999. Keeps the characters as
/// sent, since the HMAC is over them, not over the number.
final class SlackRequestTimestamp {
  const SlackRequestTimestamp._(this._wire, this.seconds);

  /// [s] as a timestamp, or null when it is not digits alone, or names a
  /// time after the year 9999.
  static SlackRequestTimestamp? parse(String s) {
    // Bounded in whole seconds: a timestamp turned into a DateTime, or
    // multiplied out, can throw or overflow.
    if (!_digits.hasMatch(s)) return null;
    final seconds = int.tryParse(s);
    if (seconds == null || seconds > _latestSeconds) return null;
    return SlackRequestTimestamp._(s, seconds);
  }

  static final _digits = RegExp(r'^[0-9]+$');

  /// Seconds since the epoch in the year 9999: later is no timestamp.
  static const _latestSeconds = 253402300799;

  final String _wire;

  /// Seconds since the epoch.
  final int seconds;

  @override
  bool operator ==(Object other) =>
      other is SlackRequestTimestamp && other._wire == _wire;

  @override
  int get hashCode => _wire.hashCode;

  /// The characters exactly as sent.
  @override
  String toString() => _wire;
}

/// What the headers vouched for: a timestamp inside the window, and the
/// signature offered for it, still to be compared against the body. Only
/// [SlackDeliveryCheck.checkHeaders] makes one.
final class SlackSignedHeaders {
  const SlackSignedHeaders._(this._timestamp, this._signature);

  final SlackRequestTimestamp _timestamp;

  /// The hex after `v0=`, lower-cased.
  final String _signature;
}

/// The workspaces (team ids) deliveries are taken from. Never empty: there is
/// no "any workspace", so a relay can't be built that takes every workspace
/// the app is installed in.
final class SlackWorkspaces {
  const SlackWorkspaces._(this._ids);

  /// [ids], or null when there are none.
  static SlackWorkspaces? of(Iterable<SlackWorkspaceId> ids) {
    final kept = Set<SlackWorkspaceId>.unmodifiable(ids);
    return kept.isEmpty ? null : SlackWorkspaces._(kept);
  }

  /// A comma-separated list, as `SLACK_TEAM_IDS` holds it, blanks and
  /// spaces aside; null when none is left.
  static SlackWorkspaces? parse(String commaSeparated) => of([
    for (final part in commaSeparated.split(','))
      ?SlackWorkspaceId.parse(part.trim()),
  ]);

  final Set<SlackWorkspaceId> _ids;

  bool contains(SlackWorkspaceId workspace) => _ids.contains(workspace);
}

final class SlackDeliveryCheck implements ChecksDeliveries<SlackSignedHeaders> {
  SlackDeliveryCheck({
    required this.secret,
    required this.workspaces,
    this.maxTimestampSkew = const Duration(minutes: 5),
  });

  final SlackSigningSecret secret;

  final SlackWorkspaces workspaces;

  /// How far the signed timestamp may be from now, either way. Slack's
  /// docs say 5 minutes; it bounds how long a captured delivery can be
  /// replayed at all.
  final Duration maxTimestampSkew;

  @override
  RelayedEventSource get source => slackEventSource;

  @override
  HeaderCheck<SlackSignedHeaders> checkHeaders(
    DeliveryHeaders headers,
    DateTime now,
  ) {
    final wireTimestamp = headers['x-slack-request-timestamp'];
    if (wireTimestamp == null || wireTimestamp.isEmpty) {
      return const HeadersRefused(
        RefusalStatus.unauthorized,
        'no x-slack-request-timestamp',
      );
    }
    final timestamp = SlackRequestTimestamp.parse(wireTimestamp);
    if (timestamp == null) {
      return const HeadersRefused(
        RefusalStatus.unauthorized,
        'x-slack-request-timestamp is not a time',
      );
    }
    final skew = now.millisecondsSinceEpoch ~/ 1000 - timestamp.seconds;
    if (skew.abs() > maxTimestampSkew.inSeconds) {
      return HeadersRefused(
        RefusalStatus.unauthorized,
        'timestamp ${skew}s off',
      );
    }
    final presented = headers['x-slack-signature'];
    if (presented == null || !presented.startsWith('v0=')) {
      return const HeadersRefused(
        RefusalStatus.unauthorized,
        'no v0= x-slack-signature',
      );
    }
    // No Content-Type check: it is outside the signature, and the parse
    // reads the shape from the signed bytes.
    return HeadersVouch(
      SlackSignedHeaders._(timestamp, presented.substring(3).toLowerCase()),
    );
  }

  @override
  BodyVerdict checkBody(SlackSignedHeaders vouched, Uint8List body) {
    final expected = secret.sign(vouched._timestamp, body);
    if (!constantTimeEquals(expected, vouched._signature)) {
      return const Refuse(RefusalStatus.unauthorized, 'signature mismatch');
    }
    // Authentic from here: the workspace, then record.
    final SlackWorkspaceId workspace;
    switch (readSlackDelivery(body)) {
      case SlackHandshake(:final challenge):
        // No team on the handshake: the app may be installed nowhere yet.
        return Record(response: JsonObject.of({'challenge': challenge}));
      case SlackMalformed(:final reason):
        return Refuse(RefusalStatus.badRequest, reason);
      case SlackNotCovered(workspace: final w):
        workspace = w;
      case SlackDeliveredEvent(:final event):
        workspace = event.workspace;
      case SlackDeliveredInteraction(:final interaction):
        workspace = interaction.workspace;
    }
    if (!workspaces.contains(workspace)) {
      return const Refuse(RefusalStatus.forbidden, 'workspace not allowed');
    }
    return const Record();
  }
}
