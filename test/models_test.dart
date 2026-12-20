// The legacy import paths are deprecated on purpose: they are tested here.
// ignore_for_file: deprecated_member_use_from_same_package, deprecated_member_use

import 'dart:async';

import 'package:ntp_dart/models/accurate_time.dart' as legacy_accurate_time;
import 'package:ntp_dart/models/libraries/libraries.dart' as legacy_libraries;
import 'package:ntp_dart/models/libraries/ntp_base.dart' as legacy_base;
import 'package:ntp_dart/models/libraries/ntp_io.dart' as legacy_io;
import 'package:ntp_dart/models/libraries/ntp_web.dart' as legacy_web;
import 'package:ntp_dart/models/models.dart' as legacy_models;
import 'package:ntp_dart/models/ntp_response.dart' as legacy_response;
import 'package:ntp_dart/ntp_dart.dart';
import 'package:ntp_dart/src/clients/ntp_client_web.dart' as web;
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('NtpServer', () {
    test('lists the curated public servers', () {
      expect(NtpServer.google.host, 'time.google.com');
      expect(NtpServer.cloudflare.host, 'time.cloudflare.com');
      expect(NtpServer.facebook.host, 'time.facebook.com');
      expect(NtpServer.microsoft.host, 'time.windows.com');
      expect(NtpServer.apple.host, 'time.apple.com');
      expect(NtpServer.nist.host, 'time.nist.gov');
      expect(NtpServer.pool.host, 'pool.ntp.org');
    });

    test('keeps the deprecated url getter', () {
      for (final server in NtpServer.values) {
        expect(server.url, server.host);
      }
    });
  });

  group('NtpResponse', () {
    final response = NtpResponse(
      dateTime: DateTime.utc(2026, 6, 1, 12),
      offset: const Duration(milliseconds: 120),
      roundTripDelay: const Duration(milliseconds: 20),
      server: 'time.google.com',
      stratum: 1,
      referenceId: 'GOOG',
    );

    test('defaults the protocol fields to unspecified', () {
      final minimal = NtpResponse(
        dateTime: DateTime.utc(2026),
        offset: Duration.zero,
        roundTripDelay: Duration.zero,
        server: 'cache',
      );

      expect(minimal.stratum, 0);
      expect(minimal.leapIndicator, 0);
      expect(minimal.referenceId, isNull);
      expect(minimal.rootDelay, Duration.zero);
      expect(minimal.rootDispersion, Duration.zero);
    });

    test('copyWith replaces only the given fields', () {
      final copy = response.copyWith(
        offset: const Duration(seconds: 1),
        stratum: 2,
      );

      expect(copy.offset, const Duration(seconds: 1));
      expect(copy.stratum, 2);
      expect(copy.dateTime, response.dateTime);
      expect(copy.server, response.server);
      expect(copy.referenceId, response.referenceId);
      expect(response.copyWith(), response);
    });

    test('compares by value', () {
      final same = response.copyWith();

      expect(same, response);
      expect(same.hashCode, response.hashCode);
      expect(response.copyWith(stratum: 2), isNot(response));
    });

    test('toString() summarizes the measurement', () {
      expect(
        '$response',
        allOf(contains('offset: 120000µs'), contains('stratum: 1')),
      );
    });
  });

  group('exceptions', () {
    test('NtpException describes itself and its cause', () {
      expect('${const NtpException('boom')}', 'NtpException: boom');
      expect(
        '${const NtpException('boom', cause: 'why')}',
        'NtpException: boom (why)',
      );
      expect(const NtpException('boom'), isA<Exception>());
    });

    test('NtpTimeoutException is also a TimeoutException', () {
      const exception = NtpTimeoutException(
        'too slow',
        duration: Duration(seconds: 5),
      );

      expect(exception, isA<TimeoutException>());
      expect(exception, isA<NtpException>());
      expect(exception.duration, const Duration(seconds: 5));
    });

    test('NtpKissOfDeathException exposes the kiss code', () {
      final exception = NtpKissOfDeathException('DENY');

      expect(exception.code, 'DENY');
      expect(exception.message, contains('DENY'));
    });
  });

  group('NtpBase.query', () {
    test('measures the offset around now()', () async {
      final client = ScriptedNowClient(
        () async => DateTime.now().add(const Duration(seconds: 7)),
      );

      final response = await client.query();

      expect(response.offset.inSeconds, closeTo(7, 1));
      expect(response.server, 'fake.server');
      expect(response.dateTime.isUtc, isTrue);
      expect(client.endpoint, 'fake.server:123');
    });

    test('takes the requested samples and keeps the fastest', () async {
      var calls = 0;
      final client = ScriptedNowClient(() async {
        calls++;
        await Future<void>.delayed(
          Duration(milliseconds: calls == 1 ? 60 : 2),
        );
        return DateTime.now();
      });

      final response = await client.query(samples: 3);

      expect(calls, 3);
      expect(response.roundTripDelay.inMilliseconds, lessThan(50));
    });

    test('ends the burst at the first failure', () async {
      var calls = 0;
      final client = ScriptedNowClient(() async {
        if (++calls > 1) throw Exception('down');
        return DateTime.now();
      });

      await client.query(samples: 4);
      expect(calls, 2);
    });

    test('rethrows when the first sample fails', () async {
      final failure = Exception('down');
      final client = ScriptedNowClient(() async => throw failure);

      await expectLater(client.query(samples: 3), throwsA(same(failure)));
    });

    test('rejects a non-positive number of samples', () async {
      final client = ScriptedNowClient(() async => DateTime.now());

      await expectLater(client.query(samples: 0), throwsRangeError);
    });
  });

  group('legacy import paths', () {
    test('still expose the public API', () {
      expect(legacy_models.AccurateTime.syncInterval, isA<Duration>());
      expect(legacy_accurate_time.NtpServer.google, same(NtpServer.google));
      expect(
        legacy_accurate_time.AccurateTime.retryCooldown,
        AccurateTime.retryCooldown,
      );
      expect(const legacy_libraries.NtpClient(), isA<legacy_base.NtpBase>());
      expect(const legacy_io.NtpClient(), isA<NtpClient>());
      expect(const legacy_web.NtpClient(), isA<web.NtpClient>());
      expect(
        legacy_response.NtpResponse(
          dateTime: DateTime.utc(2026),
          offset: Duration.zero,
          roundTripDelay: Duration.zero,
          server: 'cache',
        ),
        isA<NtpResponse>(),
      );
    });
  });
}
