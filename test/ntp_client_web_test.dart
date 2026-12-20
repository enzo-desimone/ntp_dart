import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ntp_dart/ntp_dart.dart' show NtpException, NtpTimeoutException;
import 'package:ntp_dart/src/clients/ntp_client_web.dart';
import 'package:test/test.dart';

/// Runs [body] with every HTTP request answered by [handler].
Future<T> withHttp<T>(
  Future<http.Response> Function(http.Request request) handler,
  Future<T> Function() body,
) {
  return http.runWithClient(body, () => MockClient(handler));
}

Future<http.Response> Function(http.Request) respond(
  String body, {
  int status = 200,
  Map<String, String> headers = const {},
}) {
  return (_) async => http.Response(body, status, headers: headers);
}

void main() {
  group('endpoint', () {
    test('queries a CORS-enabled endpoint by default', () async {
      Uri? requested;

      final response = await withHttp(
        (request) async {
          requested = request.url;
          return http.Response('ts=1760428800.125\n', 200);
        },
        () => const NtpClient(server: 'ignored.example.org').query(),
      );

      expect('$requested', 'https://www.cloudflare.com/cdn-cgi/trace');
      expect(response.server, '$requested');
      expect(const NtpClient().endpoint, '$requested');
    });

    test('queries apiUrl and reads it with the built-in parser', () async {
      Uri? requested;
      const client = NtpClient(
        apiUrl: 'https://time.example.org/now',
        isUtc: true,
      );

      final time = await withHttp(
        (request) async {
          requested = request.url;
          return http.Response(DateTime.now().toUtc().toIso8601String(), 200);
        },
        client.now,
      );

      expect('$requested', 'https://time.example.org/now');
      expect(client.endpoint, 'https://time.example.org/now');
      expect(time.difference(DateTime.now()).inSeconds, closeTo(0, 2));
    });

    test('reports telemetry as unspecified', () async {
      final response = await withHttp(
        respond('Wed, 14 Oct 2026 08:00:00 GMT'),
        () => const NtpClient().query(),
      );

      expect(response.stratum, 0);
      expect(response.referenceId, 'WEB');
    });
  });

  group('time zone', () {
    for (final isUtc in [true, false]) {
      test('now() honours isUtc: $isUtc', () async {
        final client = NtpClient(
          apiUrl: 'https://mock.api/time',
          isUtc: isUtc,
          parseResponse: (_) => DateTime.utc(2026, 6, 1, 12),
        );

        final time = await withHttp(respond('ok'), client.now);

        expect(time.isUtc, isUtc);
      });
    }
  });

  group('parsing', () {
    /// The offset measured against a server whose clock reads [body].
    Future<Duration> offsetFor(
      String body, {
      http.Response Function(String body)? build,
      DateTime Function(http.Response)? parseResponse,
    }) async {
      final client = NtpClient(
        apiUrl: 'https://mock.api/time',
        parseResponse: parseResponse,
      );
      final response = await withHttp(
        (_) async => build?.call(body) ?? http.Response(body, 200),
        client.query,
      );
      return response.offset;
    }

    test('reads the default RFC 1123 body', () async {
      final time = await withHttp(
        respond('Wed, 14 Oct 2026 08:00:00 GMT'),
        const NtpClient(isUtc: true).now,
      );

      expect(time.isUtc, isTrue);
      expect([time.year, time.month, time.day], [2026, 10, 14]);
    });

    test('assumes the middle of the second for whole-second sources', () async {
      // Same instant, reported with and without sub-second precision.
      final precise = await offsetFor('ts=1760428800.250');
      final whole = await offsetFor('ts=1760428800.000');
      final rfc1123 = await offsetFor('Tue, 14 Oct 2025 08:00:00 GMT');

      expect((whole - precise).inMilliseconds, closeTo(250, 100));
      expect((rfc1123 - precise).inMilliseconds, closeTo(250, 100));
    });

    test('does not adjust the result of a custom parseResponse', () async {
      final instant = DateTime.utc(2025, 10, 14, 8);

      final custom = await offsetFor('ok', parseResponse: (_) => instant);
      final precise = await offsetFor('ts=1760428800.250');

      expect((custom - precise).inMilliseconds, closeTo(-250, 100));
    });

    test('uses a custom parseResponse', () async {
      final client = NtpClient(
        apiUrl: 'https://mock.api/time',
        isUtc: true,
        parseResponse: (response) {
          final json = jsonDecode(response.body) as Map<String, dynamic>;
          return DateTime.parse(json['utc_datetime'] as String);
        },
      );

      final time = await withHttp(
        respond('{"utc_datetime": "2026-05-30T12:00:00Z"}'),
        client.now,
      );

      expect([time.year, time.month, time.day], [2026, 5, 30]);
    });

    test('falls back to the Date header', () async {
      final offset = await offsetFor(
        'ok',
        build: (body) => http.Response(
          body,
          200,
          headers: {'date': 'Tue, 14 Oct 2025 08:00:00 GMT'},
        ),
      );

      expect(offset.inDays, lessThan(-300));
    });

    test('parseWebDateString supports the documented formats', () {
      expect(
        NtpClient.parseWebDateString('fl=29f12\nts=1760428800.125\nip=1.1.1.1'),
        DateTime.utc(2025, 10, 14, 8, 0, 0, 125),
      );
      expect(
        NtpClient.parseWebDateString('2026-10-14T08:00:00.500Z'),
        DateTime.utc(2026, 10, 14, 8, 0, 0, 500),
      );
      expect(
        NtpClient.parseWebDateString(
          'ok',
          dateHeader: 'Wed, 14 Oct 2026 08:00:00 GMT',
        ),
        DateTime.utc(2026, 10, 14, 8),
      );
      expect(
        () => NtpClient.parseWebDateString('ok'),
        throwsFormatException,
      );
    });
  });

  group('failures', () {
    test('throws NtpTimeoutException on HTTP timeout', () async {
      await expectLater(
        withHttp(
          (_) async {
            await Future<void>.delayed(const Duration(seconds: 2));
            return http.Response('Wed, 14 Oct 2026 08:00:00 GMT', 200);
          },
          const NtpClient(timeout: 1).now,
        ),
        throwsA(allOf(isA<NtpTimeoutException>(), isA<TimeoutException>())),
      );
    });

    test('throws on an HTTP error status', () async {
      await expectLater(
        withHttp(respond('Internal Error', status: 500), const NtpClient().now),
        throwsA(
          isA<NtpException>()
              .having((e) => e.message, 'message', contains('Error 500')),
        ),
      );
    });

    test('wraps a network failure', () async {
      final failure = http.ClientException('Failed to fetch');

      await expectLater(
        withHttp((_) async => throw failure, const NtpClient().now),
        throwsA(
          isA<NtpException>().having((e) => e.cause, 'cause', same(failure)),
        ),
      );
    });

    test('wraps an unreadable body', () async {
      await expectLater(
        withHttp(respond('not a date'), const NtpClient().now),
        throwsA(
          isA<NtpException>()
              .having((e) => e.cause, 'cause', isA<FormatException>()),
        ),
      );
    });

    test('wraps an error thrown by a custom parseResponse', () async {
      final client = NtpClient(
        apiUrl: 'https://mock.api/time',
        parseResponse: (response) =>
            DateTime.parse((jsonDecode(response.body) as Map)['x'] as String),
      );

      await expectLater(
        withHttp(respond('{}'), client.now),
        throwsA(
          isA<NtpException>().having((e) => e.cause, 'cause', isA<TypeError>()),
        ),
      );
    });
  });

  group('multi-sample burst', () {
    test('selects the request with the lowest round-trip delay', () async {
      var requests = 0;

      final response = await withHttp(
        (_) async {
          requests++;
          await Future<void>.delayed(
            Duration(milliseconds: requests == 1 ? 60 : 2),
          );
          return http.Response('ts=1760428800.250', 200);
        },
        () => const NtpClient().query(samples: 3),
      );

      expect(requests, 3);
      expect(response.roundTripDelay.inMilliseconds, lessThan(50));
    });

    test('ends at the first failed request', () async {
      var requests = 0;

      final response = await withHttp(
        (_) async => ++requests == 1
            ? http.Response('ts=1760428800.250', 200)
            : http.Response('Internal Error', 500),
        () => const NtpClient().query(samples: 4),
      );

      expect(requests, 2);
      expect(response.referenceId, 'WEB');
    });
  });
}
