import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';

/// How far a clock can be from the real time, and still be right.
///
/// On the web, the time itself can be wrong by half a second.
const tolerance = Duration(milliseconds: kIsWeb ? 600 : 100);

/// "2.318 s late", "4 min 10 s ahead". A clock with a positive [offset] is
/// late.
String describeOffset(Duration offset) =>
    '${describeAmount(offset)} ${offset.isNegative ? 'ahead' : 'late'}';

/// "2.318 s", "4 min 10 s", "3 h 20 min", "12 days".
String describeAmount(Duration duration) {
  final amount = duration.abs();
  return switch (amount) {
    < const Duration(minutes: 1) =>
      '${(amount.inMilliseconds / 1000).toStringAsFixed(kIsWeb ? 1 : 3)} s',
    < const Duration(hours: 1) =>
      '${amount.inMinutes} min ${amount.inSeconds % 60} s',
    < const Duration(days: 2) =>
      '${amount.inHours} h ${amount.inMinutes % 60} min',
    _ => '${amount.inDays} days',
  };
}

/// "12 ms".
String describeDelay(Duration delay) =>
    '${(delay.inMicroseconds / 1000).round()} ms';

/// "10:00:00.0", or "10:00:00" on the web, which is less precise.
String describeTime(DateTime time) =>
    time.toIso8601String().substring(11, kIsWeb ? 19 : 21);

/// What the user has in front of them.
String deviceName(Size window) => switch (defaultTargetPlatform) {
  TargetPlatform.android ||
  TargetPlatform.iOS => window.shortestSide < 600 ? 'phone' : 'tablet',
  _ => 'computer',
};
