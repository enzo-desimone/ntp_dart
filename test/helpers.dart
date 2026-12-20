import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ntp_dart/ntp_dart.dart';
import 'package:ntp_dart/src/protocol/ntp_packet.dart';
import 'package:test/test.dart';

/// Device clocks under the control of a test.
///
/// A suspension and a forward clock change move the two clocks in exactly the
/// same way; what tells them apart is the offset a server reports afterwards,
/// which [serverOffset] computes.
class FakeClock {
  FakeClock([DateTime? start]) : wall = start ?? DateTime.utc(2026, 6, 1, 12);

  /// The wall clock of the device.
  DateTime wall;

  /// The monotonic clock of the device.
  Duration monotonic = const Duration(hours: 1);

  Duration _changed = Duration.zero;

  /// Makes [AccurateTime] read these clocks.
  void install() {
    AccurateTime.debugSetClocks(
      wallClock: () => wall,
      monotonicClock: () => monotonic,
    );
  }

  /// Lets [duration] pass with the device awake.
  void elapse(Duration duration) {
    wall = wall.add(duration);
    monotonic += duration;
  }

  /// Lets [duration] pass with the device suspended: the monotonic clock of
  /// Android and Linux does not count it.
  void suspend(Duration duration) {
    wall = wall.add(duration);
  }

  /// Moves the wall clock by [amount] without any time passing.
  void changeWallClock(Duration amount) {
    wall = wall.add(amount);
    _changed += amount;
  }

  /// The offset a server reports for a device that was [initial] away from
  /// the true time before any [changeWallClock].
  Duration serverOffset(Duration initial) => initial - _changed;
}

/// A scripted time source installed in place of the real [NtpClient].
class FakeTimeSource {
  FakeTimeSource({this.offset = Duration.zero});

  /// The offset reported by the next successful query.
  Duration offset;

  /// When set, every query fails with this error.
  Exception? error;

  /// When set, decides per host whether the query fails.
  Exception? Function(String host)? errorFor;

  /// When `true`, each query waits until its entry in [pending] completes.
  bool hold = false;

  /// One completer per query started while [hold] was `true`.
  final List<Completer<void>> pending = [];

  int queries = 0;
  final List<String> hosts = [];
  int? lastPort;
  int? lastTimeout;
  int? lastSamples;

  /// Routes the synchronizations of [AccurateTime] to this source.
  void install() {
    AccurateTime.ntpClientFactory = ({
      server = 'pool.ntp.org',
      port = 123,
      timeout = 5,
      isUtc = true,
    }) =>
        _FakeSourceClient(this, server: server, port: port, timeout: timeout);
  }

  /// Lets every held query proceed.
  void release() {
    for (final completer in pending) {
      if (!completer.isCompleted) completer.complete();
    }
  }
}

class _FakeSourceClient extends NtpBase implements NtpClient {
  _FakeSourceClient(
    this._source, {
    required super.server,
    required super.port,
    required super.timeout,
  }) : super(isUtc: true);

  final FakeTimeSource _source;

  @override
  Future<DateTime> now() async => (await query()).dateTime;

  @override
  Future<NtpResponse> query({int samples = 1}) async {
    _source
      ..queries += 1
      ..hosts.add(server)
      ..lastPort = port
      ..lastTimeout = timeout
      ..lastSamples = samples;

    if (_source.hold) {
      final gate = Completer<void>();
      _source.pending.add(gate);
      await gate.future;
    }

    final error = _source.errorFor?.call(server) ?? _source.error;
    if (error != null) throw error;

    return NtpResponse(
      dateTime: DateTime.now().add(_source.offset),
      offset: _source.offset,
      roundTripDelay: const Duration(milliseconds: 20),
      server: server,
      stratum: 2,
      referenceId: '10.0.0.1',
    );
  }
}

/// A client whose [now] is scripted; [query] is the default of [NtpBase].
class ScriptedNowClient extends NtpBase {
  ScriptedNowClient(this._now, {super.server = 'fake.server'})
      : super(isUtc: true);

  final Future<DateTime> Function() _now;

  @override
  Future<DateTime> now() => _now();
}

/// Builds the reply an NTP server would send to [requestPacket].
Uint8List createMockNtpResponse({
  required Uint8List requestPacket,
  int stratum = 1,
  int leapIndicator = 0,
  int mode = 4,
  String referenceId = 'LOCL',
  DateTime? receiveTime,
  DateTime? transmitTime,
  int rootDelay = 0,
  int rootDispersion = 0,
  bool spoofOrigin = false,
}) {
  final response = Uint8List(ntpPacketLength);
  response[0] = ((leapIndicator & 0x03) << 6) | (0x03 << 3) | (mode & 0x07);
  response[1] = stratum & 0xFF;
  response[2] = 4;
  response[3] = 0xEC;
  response.setRange(
    12,
    16,
    latin1.encode(referenceId.padRight(4, '\x00').substring(0, 4)),
  );

  for (var i = 0; i < 8; i++) {
    response[24 + i] =
        spoofOrigin ? (requestPacket[40 + i] ^ 0xFF) : requestPacket[40 + i];
  }

  final view = ByteData.view(response.buffer)
    ..setUint32(4, rootDelay)
    ..setUint32(8, rootDispersion);
  writeNtpTimestamp(view, 32, receiveTime ?? DateTime.now());
  writeNtpTimestamp(view, 40, transmitTime ?? DateTime.now());

  return response;
}

/// Starts a UDP server on the loopback interface that hands every datagram it
/// receives to [onRequest]. It is closed when the current test ends.
Future<RawDatagramSocket> startUdpServer(
  void Function(RawDatagramSocket server, Datagram request) onRequest,
) async {
  final server = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((event) {
    if (event != RawSocketEvent.read) return;
    final datagram = server.receive();
    if (datagram != null) onRequest(server, datagram);
  });
  addTearDown(server.close);
  return server;
}

/// A client pointed at [server] on the loopback interface.
NtpClient loopbackClient(RawDatagramSocket server, {int timeout = 2}) {
  return NtpClient(
    server: '127.0.0.1',
    port: server.port,
    timeout: timeout,
    isUtc: true,
  );
}
