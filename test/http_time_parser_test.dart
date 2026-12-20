import 'package:ntp_dart/src/protocol/http_time_parser.dart';
import 'package:test/test.dart';

void main() {
  final october14 = DateTime.utc(2026, 10, 14, 8);

  group('parseHttpTime', () {
    test('reads an RFC 1123 HTTP-date', () {
      expect(
        parseHttpTime('Wed, 14 Oct 2026 08:00:00 GMT'),
        (time: october14, wholeSeconds: true),
      );
      expect(
        parseHttpTime(' "Wed, 14 Oct 2026 08:00:00 GMT"\n').time,
        october14,
        reason: 'quotes and whitespace are ignored',
      );
    });

    test('reads the ts= line of a Cloudflare trace', () {
      expect(
        parseHttpTime('fl=29f12\nts=1760428800.125\nip=1.1.1.1'),
        (time: DateTime.utc(2025, 10, 14, 8, 0, 0, 125), wholeSeconds: false),
      );
      expect(
        parseHttpTime('fl=29f12\r\nts=1760428800.000\r\nip=1.1.1.1'),
        (time: DateTime.utc(2025, 10, 14, 8), wholeSeconds: true),
      );
      expect(parseHttpTime('ts=1760428800').wholeSeconds, isTrue);
    });

    test('reads a bare Unix timestamp', () {
      expect(
        parseHttpTime('1760428800'),
        (time: DateTime.utc(2025, 10, 14, 8), wholeSeconds: true),
      );
      expect(
        parseHttpTime('1760428800.5'),
        (time: DateTime.utc(2025, 10, 14, 8, 0, 0, 500), wholeSeconds: false),
      );
      expect(
        parseHttpTime('1760428800250'),
        (time: DateTime.utc(2025, 10, 14, 8, 0, 0, 250), wholeSeconds: false),
      );
    });

    test('reads an ISO-8601 date and time', () {
      expect(
        parseHttpTime('2026-10-14T08:00:00.500Z'),
        (time: DateTime.utc(2026, 10, 14, 8, 0, 0, 500), wholeSeconds: false),
      );
      expect(
        parseHttpTime('2026-10-14T10:00:00+02:00'),
        (time: october14, wholeSeconds: true),
      );
    });

    test('reads an ISO-8601 time without zone as UTC', () {
      expect(parseHttpTime('2026-10-14T08:00:00').time, october14);
      expect(parseHttpTime('2026-10-14 08:00:00.000').time, october14);
    });

    test('falls back to the Date header', () {
      expect(
        parseHttpTime('ok', dateHeader: 'Wed, 14 Oct 2026 08:00:00 GMT'),
        (time: october14, wholeSeconds: true),
      );
    });

    test('prefers the body over the Date header', () {
      expect(
        parseHttpTime(
          '2026-10-14T08:00:00Z',
          dateHeader: 'Thu, 01 Jan 2026 00:00:00 GMT',
        ).time,
        october14,
      );
    });

    test('rejects anything else', () {
      for (final body in [
        '',
        'ok',
        '12345',
        '20261014',
        '2026-10-14',
        'Wed, 99 Oct 2026 08:00:00 GMT',
        'Wed, 14 Foo 2026 08:00:00 GMT',
        '{"utc_datetime": "2026-10-14T08:00:00Z"}',
      ]) {
        expect(
          () => parseHttpTime(body),
          throwsFormatException,
          reason: 'body: "$body"',
        );
      }
    });
  });
}
