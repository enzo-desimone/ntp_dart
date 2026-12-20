import 'dart:math';
import 'dart:typed_data';

import 'package:ntp_dart/ntp_dart.dart';
import 'package:ntp_dart/src/protocol/ntp_packet.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('buildNtpRequest', () {
    test('builds a 48-byte client packet (LI 0, VN 3, mode 3)', () {
      final request = buildNtpRequest(Random(1));

      expect(request, hasLength(48));
      expect(request[0], 0x1B);
      expect(request.sublist(1, 40), everyElement(0));
    });

    test('carries a random, non-zero nonce as Transmit Timestamp', () {
      final random = Random(1);
      final first = buildNtpRequest(random);
      final second = buildNtpRequest(random);

      expect(first.sublist(40), isNot(everyElement(0)));
      expect(first.sublist(40), isNot(second.sublist(40)));
      expect(
          buildNtpRequest(_ZeroRandom()).sublist(40), isNot(everyElement(0)));
    });
  });

  group('timestamps', () {
    test('write and read preserve microsecond precision', () {
      final packet = Uint8List(48);
      final view = ByteData.view(packet.buffer);

      for (final micro in [0, 1, 7, 123456, 500000, 876543, 999999]) {
        final expected = DateTime.utc(2026, 10, 14, 12, 30, 45, 0, micro);
        writeNtpTimestamp(view, 40, expected);

        expect(
          parseNtpTimestamps(packet).transmitTimestamp,
          expected,
          reason: 'microsecond=$micro',
        );
      }
    });

    test('an instant before 1970 keeps the right second', () {
      final view = ByteData(8);

      writeNtpTimestamp(view, 0, DateTime.utc(1969, 12, 31, 23, 59, 59, 500));

      expect(view.getUint32(0), 2208988800 - 1);
      expect(view.getUint32(4), 0x80000000);
    });

    test('reads Era 0 (1970-2036)', () {
      final packet = Uint8List(48);
      // 2026-01-01T00:00:00Z is 1767225600 Unix seconds.
      ByteData.view(packet.buffer).setUint32(40, 1767225600 + 2208988800);

      expect(
        parseNtpTimestamps(packet).transmitTimestamp,
        DateTime.utc(2026),
      );
    });

    test('reads Era 1 after the 2036 rollover (RFC 4330)', () {
      final packet = Uint8List(48);
      ByteData.view(packet.buffer).setUint32(40, 1000);

      final transmit = parseNtpTimestamps(packet).transmitTimestamp;
      expect(transmit.year, 2036);
      expect(transmit.isUtc, isTrue);
    });

    test('parseNtpTimestamps rejects a truncated packet', () {
      expect(
        () => parseNtpTimestamps(Uint8List(20)),
        throwsA(isA<NtpException>()),
      );
    });

    test('matchesOriginTimestamp compares bytes 24-31 with bytes 40-47', () {
      final request = Uint8List(48);
      final response = Uint8List(48);
      for (var i = 0; i < 8; i++) {
        request[40 + i] = i + 10;
        response[24 + i] = i + 10;
      }
      expect(matchesOriginTimestamp(response, request), isTrue);

      response[24] = 99;
      expect(matchesOriginTimestamp(response, request), isFalse);
      expect(matchesOriginTimestamp(Uint8List(10), request), isFalse);
    });
  });

  group('decodeNtpResponse', () {
    final request = buildNtpRequest(Random(7));
    final originate = DateTime.utc(2026, 6, 1, 12);
    final originateMicros = originate.microsecondsSinceEpoch;

    // The server is 5 s ahead, each network leg takes 10 ms and the server
    // spends 1 ms on the request.
    final receive = originate.add(const Duration(milliseconds: 5010));
    final transmit = originate.add(const Duration(milliseconds: 5011));
    const elapsedMicros = 21000;

    Uint8List reply({
      int stratum = 2,
      int leapIndicator = 0,
      int mode = 4,
      String referenceId = '\x0A\x00\x00\x01',
      bool spoofOrigin = false,
    }) {
      return createMockNtpResponse(
        requestPacket: request,
        stratum: stratum,
        leapIndicator: leapIndicator,
        mode: mode,
        referenceId: referenceId,
        receiveTime: receive,
        transmitTime: transmit,
        rootDelay: 0x00010000,
        rootDispersion: 0x00008000,
        spoofOrigin: spoofOrigin,
      );
    }

    NtpMeasurementView? decode(Uint8List data) {
      final measurement = decodeNtpResponse(
        data,
        request: request,
        originateMicros: originateMicros,
        elapsedMicros: elapsedMicros,
      );
      return measurement == null
          ? null
          : (
              offsetMicros: measurement.offsetMicros,
              rttMicros: measurement.rttMicros,
              stratum: measurement.stratum,
              leapIndicator: measurement.leapIndicator,
              referenceId: measurement.referenceId,
              rootDelayMicros: measurement.rootDelayMicros,
              rootDispersionMicros: measurement.rootDispersionMicros,
            );
    }

    test('computes offset, net delay and telemetry of a valid reply', () {
      expect(decode(reply(leapIndicator: 1)), (
        offsetMicros: 5000000,
        rttMicros: 20000,
        stratum: 2,
        leapIndicator: 1,
        referenceId: '10.0.0.1',
        rootDelayMicros: 1000000,
        rootDispersionMicros: 500000,
      ));
    });

    test('reads the reference id of a stratum 1 server as ASCII', () {
      expect(decode(reply(stratum: 1, referenceId: 'GPS'))?.referenceId, 'GPS');
    });

    test('falls back to Transmit when the Receive Timestamp is missing', () {
      final data = reply()..fillRange(32, 40, 0);

      // T2 = T3: offset = ((5011 - 0) + (5011 - 21)) / 2 ms.
      expect(decode(data)?.offsetMicros, 5000500);
      expect(decode(data)?.rttMicros, elapsedMicros);
    });

    test('ignores datagrams that are not a reply to the request', () {
      expect(decode(Uint8List(10)), isNull, reason: 'truncated');
      expect(decode(reply(mode: 3)), isNull, reason: 'client mode');
      expect(decode(reply(mode: 5)), isNull, reason: 'broadcast mode');
      expect(decode(reply(spoofOrigin: true)), isNull, reason: 'bad origin');
      expect(
        decode(reply()..fillRange(40, 48, 0)),
        isNull,
        reason: 'no transmit timestamp',
      );
    });

    test("throws on a Kiss-o'-Death packet, exposing its code", () {
      expect(
        () => decode(reply(stratum: 0, referenceId: 'RATE')),
        throwsA(
          isA<NtpKissOfDeathException>()
              .having((e) => e.code, 'code', 'RATE')
              .having((e) => '$e', 'toString()', contains("Kiss-o'-Death")),
        ),
      );
    });

    test('throws when the server is not synchronized', () {
      expect(
        () => decode(reply(stratum: 16)),
        throwsA(
          isA<NtpException>()
              .having((e) => e.message, 'message', contains('stratum: 16')),
        ),
      );
      expect(
        () => decode(reply(leapIndicator: 3)),
        throwsA(
          isA<NtpException>().having(
            (e) => e.message,
            'message',
            contains('leap indicator: 3'),
          ),
        ),
      );
    });

    test('a spoofed Kiss-o\'-Death with a wrong origin is ignored', () {
      expect(
        decode(reply(stratum: 0, referenceId: 'DENY', spoofOrigin: true)),
        isNull,
      );
    });
  });
}

/// The fields of a measurement, as a record so that they compare by value.
typedef NtpMeasurementView = ({
  int offsetMicros,
  int rttMicros,
  int stratum,
  int leapIndicator,
  String? referenceId,
  int rootDelayMicros,
  int rootDispersionMicros,
});

/// A generator that only ever returns zero.
class _ZeroRandom implements Random {
  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;
}
