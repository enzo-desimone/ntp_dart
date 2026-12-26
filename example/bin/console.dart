// ignore_for_file: avoid_print
import 'dart:async';

import 'package:ntp_dart/ntp_dart.dart';

/// `true` when compiled for the web, where the time comes from an HTTP
/// endpoint instead of an NTP server.
const bool _isWeb = bool.fromEnvironment('dart.library.js_interop');

Future<void> main() async {
  _printHeader('NTP DART EXAMPLE');
  print('Device time: ${DateTime.now()}');

  await _directQuery();
  await _cachedTime();
  await _failoverAndStrictMode();
  await _clockChangesAndStream();
  await _offlineStartup();

  _printHeader('Example completed');
}

/// 1. One-off query, with the full telemetry of the measurement.
Future<void> _directQuery() async {
  _printSection('1. Direct query');
  try {
    // Three measurements; the one with the lowest round-trip delay is kept.
    final response = await const NtpClient(isUtc: true).query(samples: 3);
    print('Time:    ${response.dateTime}');
    print('Offset:  ${response.offset.inMilliseconds} ms');
    print('RTT:     ${response.roundTripDelay.inMilliseconds} ms');
    print(
      'Source:  ${response.server} (stratum ${response.stratum}, '
      'ref ${response.referenceId})',
    );
  } on NtpKissOfDeathException catch (e) {
    print('The server refused the request: ${e.code}');
  } on NtpTimeoutException catch (e) {
    print('No answer within ${e.duration}');
  } on NtpException catch (e) {
    print('Query failed: ${e.message}');
  }
}

/// 2. Synchronize once, then read the time without touching the network.
Future<void> _cachedTime() async {
  _printSection('2. AccurateTime (cached)');

  // Configure the sources once; every later call uses these settings.
  AccurateTime.configure(
    server: NtpServer.cloudflare,
    fallbackServers: [NtpServer.google, NtpServer.apple],
    samples: 3,
    syncInterval: const Duration(minutes: 30),
    // Web only: any CORS-enabled endpoint returning the current time.
    apiUrl: _isWeb ? 'https://1.1.1.1/cdn-cgi/trace' : null,
  );

  final first = await AccurateTime.now(); // Synchronizes over the network.
  final second = AccurateTime.nowSync(); // Served from the cache, instantly.
  print('now():           $first');
  print('nowSync():       $second');
  print('Offset:          ${AccurateTime.cachedOffset}');
  print('Synchronized:    ${AccurateTime.isSynchronized}');
  print('Last sync:       ${AccurateTime.lastSyncTime}');
  print('Answered by:     ${AccurateTime.lastSyncDetails?.server}');
}

/// 3. What happens when no server can be reached.
Future<void> _failoverAndStrictMode() async {
  _printSection('3. Failures: fallback vs strict mode');
  AccurateTime.clearCache();
  const unreachable = 'unreachable.invalid';

  // Default: fall back to the device clock (plus the last known offset).
  final fallback = await AccurateTime.now(
    customServer: unreachable,
    fallbackServers: [],
    timeout: 2,
  );
  print('Fallback time:   $fallback');
  print('Synchronized:    ${AccurateTime.isSynchronized}');

  // Strict: only return a time that is backed by a real synchronization.
  try {
    await AccurateTime.now(
      customServer: unreachable,
      fallbackServers: [],
      timeout: 2,
      allowFallback: false,
    );
  } on NtpException catch (e) {
    print('Strict mode threw: ${e.message}');
  }

  // Forget the failed attempt, and with it the retry cooldown.
  AccurateTime.clearCache();
}

/// 4. A live clock, and a listener for changes of the device clock.
Future<void> _clockChangesAndStream() async {
  _printSection('4. Live stream and clock changes');

  final subscription = AccurateTime.onClockTampered.listen((change) {
    final direction = change.isNegative ? 'back' : 'forward';
    print('The device clock was moved $direction by ${change.abs()}');
  });

  await AccurateTime.stream(
    interval: const Duration(seconds: 1),
    isUtc: true,
  ).take(3).forEach((tick) => print('Tick: $tick'));

  print('Tampered:        ${AccurateTime.isTampered}');
  await subscription.cancel();
}

/// 5. Start with a usable time before the first synchronization completes.
Future<void> _offlineStartup() async {
  _printSection('5. Offline startup');

  // After a successful sync, persist the offset (SharedPreferences, ...).
  final saved = AccurateTime.isSynchronized ? AccurateTime.cachedOffset : null;
  print('Offset to persist: $saved');

  // On the next launch, restore it before anything else.
  AccurateTime.clearCache();
  if (saved != null) {
    AccurateTime.restoreCache(offset: saved);
  }
  print('Time at startup:  ${AccurateTime.nowSync()}');
  // The restored offset is provisional until the network confirms it.
  print('Synchronized:     ${AccurateTime.isSynchronized}');
  await AccurateTime.now();
  print('After first sync: ${AccurateTime.isSynchronized}');
}

void _printHeader(String title) {
  print('\n================================================================');
  print(title);
  print('================================================================');
}

void _printSection(String title) {
  print('\n----------------------------------------------------------------');
  print(title);
  print('----------------------------------------------------------------');
}
