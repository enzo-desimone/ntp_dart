import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ntp_dart/ntp_dart.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  /// Replies to every request with a valid packet built by [build].
  Future<RawDatagramSocket> startNtpServer([
    Uint8List Function(Uint8List request)? build,
  ]) {
    return startUdpServer((server, datagram) {
      final reply = build?.call(datagram.data) ??
          createMockNtpResponse(requestPacket: datagram.data);
      server.send(reply, datagram.address, datagram.port);
    });
  }

  group('exchange', () {
    test('returns the server time over a loopback exchange', () async {
      final server = await startNtpServer();

      final result = await loopbackClient(server).now();

      expect(result.isUtc, isTrue);
      expect(result.difference(DateTime.now()).inSeconds, closeTo(0, 2));
    });

    test('honours isUtc: false', () async {
      final server = await startNtpServer();
      final client = NtpClient(server: '127.0.0.1', port: server.port);

      expect((await client.now()).isUtc, isFalse);
    });

    test('query() returns the RFC 5905 telemetry', () async {
      final server = await startNtpServer(
        (request) => createMockNtpResponse(
          requestPacket: request,
          referenceId: 'GOOG',
        ),
      );

      final response = await loopbackClient(server).query();

      expect(response.dateTime.isUtc, isTrue);
      expect(response.stratum, 1);
      expect(response.leapIndicator, 0);
      expect(response.referenceId, 'GOOG');
      expect(response.server, '127.0.0.1');
      expect(response.roundTripDelay, greaterThanOrEqualTo(Duration.zero));
      expect(response.offset.inSeconds.abs(), lessThan(2));
      expect(response.toString(), contains('stratum: 1'));
    });

    test('measures the offset of a server running ahead', () async {
      const ahead = Duration(minutes: 5);
      final server = await startNtpServer(
        (request) => createMockNtpResponse(
          requestPacket: request,
          receiveTime: DateTime.now().add(ahead),
          transmitTime: DateTime.now().add(ahead),
        ),
      );

      final response = await loopbackClient(server).query();

      expect(response.offset.inSeconds, closeTo(ahead.inSeconds, 2));
    });

    test('accepts an SNTP server that omits the Receive Timestamp', () async {
      final server = await startNtpServer(
        (request) =>
            createMockNtpResponse(requestPacket: request)..fillRange(32, 40, 0),
      );

      final result = await loopbackClient(server).now();

      expect(result.difference(DateTime.now()).inSeconds, closeTo(0, 2));
    });

    test('exposes the queried endpoint', () {
      expect(
        const NtpClient(server: 'time.example.org', port: 1123).endpoint,
        'time.example.org:1123',
      );
    });
  });

  group('rejections', () {
    test("throws NtpKissOfDeathException on a Kiss-o'-Death reply", () async {
      final server = await startNtpServer(
        (request) => createMockNtpResponse(
          requestPacket: request,
          stratum: 0,
          referenceId: 'RATE',
        ),
      );

      await expectLater(
        loopbackClient(server).now(),
        throwsA(
          isA<NtpKissOfDeathException>()
              .having((e) => e.code, 'code', 'RATE')
              .having((e) => '$e', 'toString()', contains("Kiss-o'-Death")),
        ),
      );
    });

    test('throws when the server clock is unsynchronized', () async {
      final server = await startNtpServer(
        (request) => createMockNtpResponse(
          requestPacket: request,
          leapIndicator: 3,
        ),
      );

      await expectLater(
        loopbackClient(server).now(),
        throwsA(
          isA<NtpException>().having(
            (e) => e.message,
            'message',
            contains('leap indicator: 3'),
          ),
        ),
      );
    });

    test('throws NtpTimeoutException when nothing answers', () async {
      final server = await startUdpServer((_, __) {});

      await expectLater(
        loopbackClient(server, timeout: 1).now(),
        throwsA(
          allOf(
            isA<NtpTimeoutException>(),
            isA<TimeoutException>(),
            isA<Exception>(),
          ),
        ),
      );
    });
  });

  group('untrusted datagrams', () {
    test('discards a spoofed origin and accepts the valid reply after it',
        () async {
      final server = await startUdpServer((server, datagram) {
        server.send(
          createMockNtpResponse(
            requestPacket: datagram.data,
            transmitTime: DateTime.now().add(const Duration(days: 1)),
            spoofOrigin: true,
          ),
          datagram.address,
          datagram.port,
        );
        Future.delayed(const Duration(milliseconds: 10), () {
          server.send(
            createMockNtpResponse(requestPacket: datagram.data),
            datagram.address,
            datagram.port,
          );
        });
      });

      final result = await loopbackClient(server).now();

      expect(result.difference(DateTime.now()).inSeconds, closeTo(0, 2));
    });

    test('drains truncated and spoofed packets queued before the valid one',
        () async {
      final server = await startUdpServer((server, datagram) {
        server
          ..send(Uint8List(10), datagram.address, datagram.port)
          ..send(
            createMockNtpResponse(
              requestPacket: datagram.data,
              spoofOrigin: true,
            ),
            datagram.address,
            datagram.port,
          );
        final valid = createMockNtpResponse(requestPacket: datagram.data);
        // Retry if the non-blocking send buffer was busy.
        if (server.send(valid, datagram.address, datagram.port) == 0) {
          Future<void>.delayed(const Duration(milliseconds: 5), () {
            server.send(valid, datagram.address, datagram.port);
          });
        }
      });

      final result = await loopbackClient(server).now();

      expect(result.difference(DateTime.now()).inSeconds, closeTo(0, 2));
    });

    test('ignores a well-formed reply sent from another port', () async {
      final impostor =
          await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(impostor.close);

      final server = await startUdpServer((server, datagram) {
        // The impostor knows the nonce but answers from the wrong port.
        impostor.send(
          createMockNtpResponse(
            requestPacket: datagram.data,
            receiveTime: DateTime.now().add(const Duration(days: 1)),
            transmitTime: DateTime.now().add(const Duration(days: 1)),
          ),
          datagram.address,
          datagram.port,
        );
        Future.delayed(const Duration(milliseconds: 20), () {
          server.send(
            createMockNtpResponse(requestPacket: datagram.data),
            datagram.address,
            datagram.port,
          );
        });
      });

      final response = await loopbackClient(server).query();

      expect(response.offset.inSeconds.abs(), lessThan(2));
    });

    test('duplicated replies do not complete the exchange twice', () async {
      final server = await startUdpServer((server, datagram) {
        final valid = createMockNtpResponse(requestPacket: datagram.data);
        for (var i = 0; i < 3; i++) {
          server.send(valid, datagram.address, datagram.port);
        }
      });

      await loopbackClient(server).now();
      // Let the event loop deliver the duplicates.
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
  });

  group('multi-sample burst', () {
    test('selects the sample with the lowest round-trip delay', () async {
      var packets = 0;
      final server = await startUdpServer((server, datagram) {
        packets++;
        final delay = Duration(milliseconds: packets == 1 ? 40 : 2);
        Future.delayed(delay, () {
          server.send(
            createMockNtpResponse(
              requestPacket: datagram.data,
              stratum: 2,
              referenceId: '\x08\x08\x08\x08',
            ),
            datagram.address,
            datagram.port,
          );
        });
      });

      final response = await loopbackClient(server).query(samples: 3);

      expect(packets, 3);
      expect(response.stratum, 2);
      expect(response.referenceId, '8.8.8.8');
      expect(response.roundTripDelay.inMilliseconds, lessThan(35));
    });

    test('an unreachable server costs a single timeout', () async {
      var packets = 0;
      final server = await startUdpServer((_, __) => packets++);
      final watch = Stopwatch()..start();

      await expectLater(
        loopbackClient(server, timeout: 1).query(samples: 4),
        throwsA(isA<NtpTimeoutException>()),
      );

      expect(packets, 1);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test("stops querying after a Kiss-o'-Death", () async {
      var packets = 0;
      final server = await startUdpServer((server, datagram) {
        packets++;
        server.send(
          createMockNtpResponse(
            requestPacket: datagram.data,
            stratum: 0,
            referenceId: 'DENY',
          ),
          datagram.address,
          datagram.port,
        );
      });

      await expectLater(
        loopbackClient(server).query(samples: 3),
        throwsA(isA<NtpKissOfDeathException>()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(packets, 1);
    });

    test('returns the samples collected before a failure', () async {
      var packets = 0;
      final server = await startUdpServer((server, datagram) {
        packets++;
        if (packets > 1) return; // Only the first request is answered.
        server.send(
          createMockNtpResponse(requestPacket: datagram.data),
          datagram.address,
          datagram.port,
        );
      });

      final response =
          await loopbackClient(server, timeout: 1).query(samples: 4);

      expect(packets, 2, reason: 'the burst ends at the first failure');
      expect(response.offset.inSeconds.abs(), lessThan(2));
    });

    test('rejects a non-positive number of samples', () async {
      final server = await startNtpServer();

      await expectLater(
        loopbackClient(server).query(samples: 0),
        throwsRangeError,
      );
    });
  });

  group('construction', () {
    test('asserts on an invalid port or timeout', () {
      expect(() => NtpClient(port: 0), throwsA(isA<AssertionError>()));
      expect(() => NtpClient(port: 70000), throwsA(isA<AssertionError>()));
      expect(() => NtpClient(timeout: 0), throwsA(isA<AssertionError>()));
      expect(() => NtpClient(timeout: -1), throwsA(isA<AssertionError>()));
    });

    test('asserts that parseResponse comes with apiUrl', () {
      expect(
        () => NtpClient(parseResponse: (_) => DateTime.now()),
        throwsA(isA<AssertionError>()),
      );
      expect(const NtpClient(apiUrl: 'https://time.example.org'), isNotNull);
    });

    test('keeps the static packet helpers available', () {
      final request = NtpClient.buildNtpPacket();
      expect(request, hasLength(48));
      expect(request[0], 0x1B);

      final view = ByteData(48);
      final time = DateTime.utc(2026, 6, 1, 12);
      NtpClient.writeNtpTimestamp(view, 40, time);
      expect(
        NtpClient.parseNtpTimestamps(view.buffer.asUint8List())
            .transmitTimestamp,
        time,
      );
      expect(
        NtpClient.matchesOriginTimestamp(Uint8List(48), Uint8List(48)),
        isTrue,
      );
    });
  });
}
