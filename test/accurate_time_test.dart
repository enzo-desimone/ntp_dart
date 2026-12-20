import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:ntp_dart/ntp_dart.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const _fiveSeconds = Duration(seconds: 5);

void main() {
  late FakeClock clock;
  late FakeTimeSource source;

  setUp(() {
    AccurateTime.debugReset();
    clock = FakeClock()..install();
    source = FakeTimeSource(offset: _fiveSeconds)..install();
  });

  tearDown(AccurateTime.debugReset);

  /// The time [AccurateTime] must return when the device is [offset] behind.
  DateTime expectedUtc([Duration offset = _fiveSeconds]) =>
      clock.wall.add(offset).toUtc();

  group('cache', () {
    test('starts empty and unsynchronized', () {
      expect(AccurateTime.cachedOffset, isNull);
      expect(AccurateTime.lastSyncTime, isNull);
      expect(AccurateTime.lastSyncDetails, isNull);
      expect(AccurateTime.isSynchronized, isFalse);
      expect(AccurateTime.isTampered, isFalse);
    });

    test('now() synchronizes once and applies the measured offset', () async {
      final time = await AccurateTime.now(isUtc: true);

      expect(time, expectedUtc());
      expect(source.queries, 1);
      expect(source.hosts, [NtpServer.google.host]);
      expect(AccurateTime.cachedOffset, _fiveSeconds);
      expect(AccurateTime.lastSyncTime, clock.wall);
      expect(AccurateTime.isSynchronized, isTrue);
    });

    test('now() honours isUtc', () async {
      expect((await AccurateTime.now()).isUtc, isFalse);
      expect((await AccurateTime.now(isUtc: true)).isUtc, isTrue);
    });

    test('now() reuses the cache within the sync interval', () async {
      await AccurateTime.now();
      clock.elapse(const Duration(minutes: 30));

      expect(await AccurateTime.now(isUtc: true), expectedUtc());
      expect(source.queries, 1);
    });

    test('now() synchronizes again once the sync interval has passed',
        () async {
      await AccurateTime.now();
      clock.elapse(const Duration(minutes: 61));

      expect(AccurateTime.isSynchronized, isFalse);
      await AccurateTime.now();
      expect(source.queries, 2);
      expect(AccurateTime.isSynchronized, isTrue);
    });

    test('syncInterval changes when the cache expires', () async {
      await AccurateTime.now();

      AccurateTime.setSyncInterval(const Duration(seconds: 10));
      expect(AccurateTime.syncInterval, const Duration(seconds: 10));
      clock.elapse(const Duration(seconds: 11));
      await AccurateTime.now();
      expect(source.queries, 2);

      AccurateTime.syncInterval = const Duration(hours: 2);
      clock.elapse(const Duration(minutes: 90));
      await AccurateTime.now();
      expect(source.queries, 2);
    });

    test('syncInterval and retryCooldown reject negative durations', () {
      const negative = Duration(seconds: -1);
      expect(() => AccurateTime.syncInterval = negative, throwsArgumentError);
      expect(() => AccurateTime.retryCooldown = negative, throwsArgumentError);
      expect(() => AccurateTime.setSyncInterval(negative), throwsArgumentError);
      expect(
        () => AccurateTime.setRetryCooldown(negative),
        throwsArgumentError,
      );
    });

    test('now(forceRefresh: true) bypasses a fresh cache', () async {
      await AccurateTime.now();
      source.offset = const Duration(seconds: 15);

      final time = await AccurateTime.now(isUtc: true, forceRefresh: true);

      expect(source.queries, 2);
      expect(AccurateTime.cachedOffset, const Duration(seconds: 15));
      expect(time, expectedUtc(const Duration(seconds: 15)));
    });

    test('a fresh cache is returned without waiting for an in-flight sync',
        () async {
      await AccurateTime.now();
      source.hold = true;
      final refresh = AccurateTime.now(forceRefresh: true);

      final time = await AccurateTime.now(isUtc: true)
          .timeout(const Duration(milliseconds: 200));
      expect(time, expectedUtc());

      source.release();
      await refresh;
    });

    test('nowToIsoString() formats the accurate time', () async {
      clock.wall = DateTime.utc(2026, 5, 30, 12);
      source.offset = Duration.zero;

      expect(await AccurateTime.nowToIsoString(), '2026-05-30T12:00:00.000Z');
    });

    test('clearCache() empties the cache', () async {
      await AccurateTime.now();

      AccurateTime.clearCache();

      expect(AccurateTime.cachedOffset, isNull);
      expect(AccurateTime.lastSyncTime, isNull);
      expect(AccurateTime.lastSyncDetails, isNull);
      expect(AccurateTime.isSynchronized, isFalse);
    });
  });

  group('failures', () {
    setUp(() => source.error = Exception('Network unreachable'));

    test('now() falls back to the device time and records the failure',
        () async {
      final time = await AccurateTime.now(isUtc: true);

      expect(time, clock.wall.toUtc());
      expect(AccurateTime.cachedOffset, isNull);
      expect(AccurateTime.lastSyncTime, isNull);
      expect(AccurateTime.lastFailedAttempt, clock.wall);
      expect(AccurateTime.isSynchronized, isFalse);
    });

    test('now(allowFallback: false) rethrows the synchronization error',
        () async {
      await expectLater(
        AccurateTime.now(allowFallback: false),
        throwsA(same(source.error)),
      );
    });

    test('now(allowFallback: false) throws during the retry cooldown',
        () async {
      await AccurateTime.now();
      expect(source.queries, 1);

      await expectLater(
        AccurateTime.now(allowFallback: false),
        throwsA(
          isA<NtpException>()
              .having((e) => e.message, 'message', contains('cooldown'))
              .having((e) => e.cause, 'cause', same(source.error)),
        ),
      );
      expect(source.queries, 1, reason: 'no retry during the cooldown');
    });

    test('the retry cooldown suppresses new attempts until it expires',
        () async {
      await AccurateTime.now();
      await AccurateTime.now();
      AccurateTime.nowSync();
      expect(source.queries, 1);

      clock.elapse(const Duration(seconds: 16));
      source.error = null;
      await AccurateTime.now();

      expect(source.queries, 2);
      expect(AccurateTime.cachedOffset, _fiveSeconds);
      expect(AccurateTime.lastFailedAttempt, isNull);
    });

    test('now(forceRefresh: true) ignores the retry cooldown', () async {
      await AccurateTime.now();
      await AccurateTime.now(forceRefresh: true);
      expect(source.queries, 2);
    });

    test('a failed resync keeps the previous offset', () async {
      source.error = null;
      await AccurateTime.now();
      clock.elapse(const Duration(hours: 2));
      source.error = Exception('Network unreachable');

      expect(await AccurateTime.now(isUtc: true), expectedUtc());
      expect(source.queries, 2);
      expect(AccurateTime.cachedOffset, _fiveSeconds);
    });

    test('query() throws when the synchronization fails', () async {
      await expectLater(AccurateTime.query(), throwsA(same(source.error)));
    });

    test('nowSync() never throws and reports the failure', () async {
      expect(AccurateTime.nowSync(isUtc: true), clock.wall.toUtc());
      await pumpEventQueue();

      expect(source.queries, 1);
      expect(AccurateTime.cachedOffset, isNull);
      expect(AccurateTime.lastFailedAttempt, isNotNull);

      for (var i = 0; i < 5; i++) {
        AccurateTime.nowSync();
      }
      await pumpEventQueue();
      expect(source.queries, 1, reason: 'cooldown prevents sync spam');
    });
  });

  group('telemetry', () {
    test('query() returns the telemetry of the synchronization', () async {
      final response = await AccurateTime.query(isUtc: true);

      expect(response.offset, _fiveSeconds);
      expect(response.dateTime, expectedUtc());
      expect(response.server, NtpServer.google.host);
      expect(response.stratum, 2);
      expect(AccurateTime.lastSyncDetails, isNotNull);
    });

    test('query() serves the cache with an up-to-date dateTime', () async {
      await AccurateTime.query();
      clock.elapse(const Duration(minutes: 10));

      final response = await AccurateTime.query(isUtc: true);

      expect(source.queries, 1);
      expect(response.dateTime, expectedUtc());
      expect(response.roundTripDelay, const Duration(milliseconds: 20));
    });
  });

  group('concurrency', () {
    setUp(() => source.hold = true);

    test('now() deduplicates concurrent synchronizations', () async {
      final first = AccurateTime.now(isUtc: true);
      final second = AccurateTime.now(isUtc: true);
      await pumpEventQueue();
      expect(source.queries, 1);

      source.release();
      expect(await first, expectedUtc());
      expect(await second, expectedUtc());
      expect(source.queries, 1);
    });

    test('nowSync() returns at once and synchronizes in the background',
        () async {
      expect(AccurateTime.nowSync(isUtc: true), clock.wall.toUtc());
      AccurateTime.nowSync();
      AccurateTime.nowSync();
      await pumpEventQueue();
      expect(source.queries, 1);
      expect(AccurateTime.cachedOffset, isNull);

      source.release();
      await pumpEventQueue();
      expect(AccurateTime.cachedOffset, _fiveSeconds);
      expect(AccurateTime.nowSync(isUtc: true), expectedUtc());
    });

    test('now(allowFallback: false) joins a failing background sync', () async {
      source.error = TimeoutException('Timeout while contacting the server');
      AccurateTime.nowSync();
      final joined = AccurateTime.now(allowFallback: false);
      await pumpEventQueue();

      source.release();
      await expectLater(joined, throwsA(isA<TimeoutException>()));
      expect(source.queries, 1);
    });

    test('clearCache() discards the result of an in-flight sync', () async {
      final pending = AccurateTime.now(isUtc: true);
      await pumpEventQueue();

      AccurateTime.clearCache();
      source.release();

      expect(await pending, expectedUtc(), reason: 'uses its own measurement');
      expect(AccurateTime.cachedOffset, isNull);
      expect(AccurateTime.lastSyncTime, isNull);
    });

    test('query() survives clearCache() during the sync', () async {
      final pending = AccurateTime.query(isUtc: true);
      await pumpEventQueue();

      AccurateTime.clearCache();
      source.release();

      final response = await pending;
      expect(response.offset, _fiveSeconds);
      expect(response.dateTime, expectedUtc());
      expect(AccurateTime.lastSyncDetails, isNull);
    });

    test('a discarded sync does not break deduplication of the next one',
        () async {
      final stale = AccurateTime.now();
      await pumpEventQueue();
      AccurateTime.clearCache();

      final current = AccurateTime.now();
      await pumpEventQueue();
      expect(source.queries, 2);

      source.pending.first.complete();
      await stale;
      await pumpEventQueue();

      final joined = AccurateTime.now();
      await pumpEventQueue();
      expect(source.queries, 2, reason: 'joins the sync still in flight');

      source.release();
      await Future.wait([current, joined]);
    });
  });

  group('servers and configuration', () {
    test('falls back to the next server when the primary fails', () async {
      source.errorFor = (host) => host == NtpServer.google.host
          ? TimeoutException('Primary server timed out')
          : null;

      await AccurateTime.now(
        fallbackServers: [NtpServer.cloudflare, NtpServer.apple],
        allowFallback: false,
      );

      expect(source.hosts, [NtpServer.google.host, NtpServer.cloudflare.host]);
      expect(AccurateTime.lastSyncDetails?.server, NtpServer.cloudflare.host);
    });

    test('customServer replaces the primary server', () async {
      await AccurateTime.now(customServer: 'ntp.example.org');
      expect(source.hosts, ['ntp.example.org']);
    });

    test('a server listed twice is queried once', () async {
      source.error = Exception('down');

      await AccurateTime.now(
        server: NtpServer.apple,
        fallbackServers: [NtpServer.apple, NtpServer.nist, NtpServer.nist],
      );

      expect(source.hosts, [NtpServer.apple.host, NtpServer.nist.host]);
    });

    test('servers resolving to the same endpoint are queried once', () async {
      // On the web every host maps to the same HTTP endpoint.
      var queries = 0;
      AccurateTime.ntpClientFactory = ({
        server = 'pool.ntp.org',
        port = 123,
        timeout = 5,
        isUtc = true,
      }) =>
          _SameEndpointClient(() => queries++);

      await AccurateTime.now(
        fallbackServers: [NtpServer.cloudflare, NtpServer.apple],
      );

      expect(queries, 1);
    });

    test('configure() sets the defaults of every call', () async {
      AccurateTime.configure(
        server: NtpServer.cloudflare,
        fallbackServers: [NtpServer.apple],
        customFallbackServers: ['ntp.example.org'],
        port: 1123,
        timeout: 2,
        samples: 3,
        syncInterval: const Duration(minutes: 5),
        retryCooldown: const Duration(seconds: 1),
      );
      source.error = Exception('down');

      await AccurateTime.now();

      expect(
        source.hosts,
        [NtpServer.cloudflare.host, NtpServer.apple.host, 'ntp.example.org'],
      );
      expect(source.lastPort, 1123);
      expect(source.lastTimeout, 2);
      expect(source.lastSamples, 3);
      expect(AccurateTime.syncInterval, const Duration(minutes: 5));
      expect(AccurateTime.retryCooldown, const Duration(seconds: 1));
    });

    test('per-call arguments win over configure()', () async {
      AccurateTime.configure(
        customServer: 'configured.example.org',
        fallbackServers: [NtpServer.apple],
        port: 1123,
        samples: 3,
      );
      source.error = Exception('down');

      await AccurateTime.now(
        server: NtpServer.nist,
        fallbackServers: [],
        port: 2123,
        timeout: 9,
        samples: 2,
      );

      expect(source.hosts, [NtpServer.nist.host]);
      expect(source.lastPort, 2123);
      expect(source.lastTimeout, 9);
      expect(source.lastSamples, 2);
    });

    test('configure() keeps the values that are not passed', () async {
      AccurateTime.configure(server: NtpServer.cloudflare, port: 1123);
      AccurateTime.configure(timeout: 7);

      await AccurateTime.now();

      expect(source.hosts, [NtpServer.cloudflare.host]);
      expect(source.lastPort, 1123);
      expect(source.lastTimeout, 7);
    });

    test('configure() validates its arguments', () {
      expect(() => AccurateTime.configure(port: 0), throwsRangeError);
      expect(() => AccurateTime.configure(port: 70000), throwsRangeError);
      expect(() => AccurateTime.configure(timeout: 0), throwsRangeError);
      expect(() => AccurateTime.configure(samples: 0), throwsRangeError);
      expect(
        () => AccurateTime.configure(
          parseResponse: (http.Response _) => DateTime.now(),
        ),
        throwsArgumentError,
      );
      expect(
        () => AccurateTime.configure(
          syncInterval: const Duration(seconds: -1),
        ),
        throwsArgumentError,
      );
    });

    test('nowSync() forwards the server arguments to the background sync',
        () async {
      source.error = Exception('down');
      AccurateTime.nowSync(
        server: NtpServer.nist,
        fallbackServers: [NtpServer.apple],
        samples: 4,
      );
      await pumpEventQueue();

      expect(source.hosts, [NtpServer.nist.host, NtpServer.apple.host]);
      expect(source.lastSamples, 4);
    });
  });

  group('restoreCache', () {
    const restored = Duration(seconds: 42);

    test('applies the offset at once but stays provisional', () async {
      source.hold = true;
      AccurateTime.restoreCache(offset: restored);

      expect(AccurateTime.cachedOffset, restored);
      expect(AccurateTime.lastSyncDetails?.referenceId, 'CACH');
      expect(AccurateTime.lastSyncDetails?.stratum, 0);
      expect(AccurateTime.isSynchronized, isFalse);
      expect(AccurateTime.isTampered, isFalse);

      expect(AccurateTime.nowSync(isUtc: true), expectedUtc(restored));
      await pumpEventQueue();
      expect(source.queries, 1, reason: 'a background sync verifies it');
      source.release();
      await pumpEventQueue();
    });

    test('reports syncTime without treating it as a clock jump', () async {
      final syncTime = clock.wall.subtract(const Duration(hours: 3));
      final events = <Duration>[];
      final subscription = AccurateTime.onClockTampered.listen(events.add);
      addTearDown(subscription.cancel);

      AccurateTime.restoreCache(offset: restored, syncTime: syncTime);
      AccurateTime.nowSync();
      await AccurateTime.now();
      await pumpEventQueue();

      expect(AccurateTime.isTampered, isFalse);
      expect(events, isEmpty);
    });

    test('keeps lastSyncTime as given', () {
      final syncTime = clock.wall.subtract(const Duration(hours: 3));

      AccurateTime.restoreCache(offset: restored, syncTime: syncTime);
      expect(AccurateTime.lastSyncTime, syncTime);

      AccurateTime.restoreCache(offset: restored);
      expect(AccurateTime.lastSyncTime, isNull);
    });

    test('the first now() verifies the restored offset on the network',
        () async {
      // The device clock was changed while the app was closed: the stored
      // offset is a day off.
      AccurateTime.restoreCache(offset: const Duration(hours: 24));

      final time = await AccurateTime.now(isUtc: true);

      expect(source.queries, 1);
      expect(time, expectedUtc());
      expect(AccurateTime.cachedOffset, _fiveSeconds);
      expect(AccurateTime.isSynchronized, isTrue);
    });

    test('the restored offset is used while offline', () async {
      source.error = Exception('offline');
      AccurateTime.restoreCache(offset: restored);

      expect(await AccurateTime.now(isUtc: true), expectedUtc(restored));
      expect(AccurateTime.cachedOffset, restored);
      await expectLater(
        AccurateTime.now(allowFallback: false),
        throwsA(isA<NtpException>()),
      );
    });
  });

  group('clock changes', () {
    late List<Duration> events;

    setUp(() async {
      events = [];
      final subscription = AccurateTime.onClockTampered.listen(events.add);
      addTearDown(subscription.cancel);
      await AccurateTime.now();
    });

    test('a device suspension is not reported as tampering', () async {
      clock.suspend(const Duration(hours: 8));

      expect(AccurateTime.isTampered, isFalse);
      expect(AccurateTime.isSynchronized, isFalse);

      expect(await AccurateTime.now(isUtc: true), expectedUtc());
      await pumpEventQueue();

      expect(source.queries, 2, reason: 'the cache is verified again');
      expect(events, isEmpty);
      expect(AccurateTime.isSynchronized, isTrue);
    });

    test('a forward change is reported once, after the next sync', () async {
      const jump = Duration(hours: 1);
      final trueTime = expectedUtc();
      clock.changeWallClock(jump);
      source.offset = clock.serverOffset(_fiveSeconds);

      expect(AccurateTime.isSynchronized, isFalse);
      AccurateTime.nowSync();
      await pumpEventQueue();
      expect(events, [jump]);
      expect(AccurateTime.nowSync(isUtc: true), trueTime);

      await AccurateTime.now();
      AccurateTime.nowSync();
      await pumpEventQueue();
      expect(events, [jump], reason: 'emitted only once');
      expect(AccurateTime.isSynchronized, isTrue);
    });

    test('a forward change cannot be confirmed while offline', () async {
      clock.changeWallClock(const Duration(hours: 1));
      source.error = Exception('offline');

      // Indistinguishable from a suspension: the last offset is still used.
      expect(await AccurateTime.now(isUtc: true), expectedUtc());
      await pumpEventQueue();
      expect(events, isEmpty);
      expect(AccurateTime.isSynchronized, isFalse);

      clock.elapse(const Duration(seconds: 16));
      await expectLater(
        AccurateTime.now(allowFallback: false),
        throwsA(isA<Exception>()),
      );
    });

    test('a backward change is corrected without the network', () async {
      const jump = Duration(hours: -1);
      final trueTime = expectedUtc();
      clock.changeWallClock(jump);

      expect(AccurateTime.nowSync(isUtc: true), trueTime);
      expect(await AccurateTime.now(isUtc: true), trueTime);
      AccurateTime.nowSync();
      await pumpEventQueue();

      expect(events, [jump], reason: 'emitted only once');
      expect(AccurateTime.isTampered, isTrue);
      expect(AccurateTime.isSynchronized, isTrue);
      expect(AccurateTime.cachedOffset, clock.serverOffset(_fiveSeconds));
      expect(source.queries, 1, reason: 'no network needed');
    });

    test('the time keeps advancing correctly after a backward change',
        () async {
      clock.changeWallClock(const Duration(hours: -1));
      AccurateTime.nowSync();
      clock.elapse(const Duration(minutes: 10));

      expect(
        AccurateTime.nowSync(isUtc: true),
        clock.wall.add(clock.serverOffset(_fiveSeconds)).toUtc(),
      );

      clock.elapse(const Duration(minutes: 55));
      expect(
        AccurateTime.isSynchronized,
        isFalse,
        reason: 'the age of the sync is not reset by the correction',
      );
    });

    test('isTampered is cleared by the next successful sync', () async {
      clock.changeWallClock(const Duration(hours: -1));
      expect(AccurateTime.isTampered, isTrue);
      source.offset = clock.serverOffset(_fiveSeconds);

      await AccurateTime.now(forceRefresh: true);
      await pumpEventQueue();

      expect(AccurateTime.isTampered, isFalse);
      expect(events, hasLength(1));
    });

    test('the tolerance grows with the age of the sync', () {
      AccurateTime.syncInterval = const Duration(hours: 24);
      clock.elapse(const Duration(hours: 10));

      // Ten hours allow 18 s of clock drift on top of the 2 s margin.
      clock.changeWallClock(const Duration(seconds: -15));
      expect(AccurateTime.isTampered, isFalse);
      expect(AccurateTime.isSynchronized, isTrue);

      clock.changeWallClock(const Duration(seconds: -15));
      expect(AccurateTime.isTampered, isTrue);
    });

    test('clock differences within the tolerance are ignored', () async {
      clock.changeWallClock(const Duration(milliseconds: 1500));
      expect(AccurateTime.isSynchronized, isTrue);

      clock.changeWallClock(const Duration(milliseconds: -3000));
      expect(AccurateTime.isSynchronized, isTrue);
      expect(AccurateTime.isTampered, isFalse);
      await pumpEventQueue();
      expect(events, isEmpty);
    });
  });

  group('stream', () {
    test('emits a synchronized value first, then periodic ticks', () async {
      final ticks = await AccurateTime.stream(
        interval: const Duration(milliseconds: 10),
        isUtc: true,
      ).take(3).toList();

      expect(ticks, List.filled(3, expectedUtc()));
      expect(source.queries, 1);
    });
  });
}

/// A client that ignores the server it is given, like the web client does.
class _SameEndpointClient extends NtpBase implements NtpClient {
  _SameEndpointClient(this._onQuery) : super(isUtc: true);

  final void Function() _onQuery;

  @override
  String get endpoint => 'https://time.example.org/now';

  @override
  Future<DateTime> now() async => (await query()).dateTime;

  @override
  Future<NtpResponse> query({int samples = 1}) async {
    _onQuery();
    throw const NtpException('down');
  }
}
