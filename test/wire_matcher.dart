import 'package:test/test.dart';

/// Matches a [T] whose characters, as `toString` gives them, are [wire]:
/// the field is the right type, and keeps what Slack sent exactly.
Matcher wire<T extends Object>(String wire) =>
    isA<T>().having((v) => v.toString(), 'characters', wire);
