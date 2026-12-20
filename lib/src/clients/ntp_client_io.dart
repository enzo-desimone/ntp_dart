/// Socket-based UDP NTP client implementation for Mobile, Desktop, and Server.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:ntp_dart/src/clients/ntp_base.dart';
import 'package:ntp_dart/src/ntp_exception.dart';
import 'package:ntp_dart/src/ntp_response.dart';
import 'package:ntp_dart/src/protocol/ntp_measurement.dart';
import 'package:ntp_dart/src/protocol/ntp_packet.dart' as packet;

/// A socket-based implementation of an NTP (Network Time Protocol) client.
///
/// This implementation communicates directly with an NTP server over UDP
/// to retrieve the current time. It is intended for platforms where raw
/// sockets are available (mobile, desktop, server) and cannot be used in
/// browser environments.
///
/// By default, it queries the public NTP pool (`pool.ntp.org`) on port 123,
/// but the [server], [port], and [timeout] parameters can be customized
/// via the constructor. [apiUrl] and [parseResponse] are ignored here.
class NtpClient extends NtpBase {
  /// Creates a new [NtpClient] instance with optional configuration parameters.
  ///
  /// - [server] specifies the NTP server hostname or IP address (default: `'pool.ntp.org'`)
  /// - [port] is the UDP port number for NTP communication (default: `123`)
  /// - [timeout] is the maximum duration in seconds to wait for a server response (default: `5`)
  const NtpClient({
    super.server,
    super.port,
    super.timeout,
    super.apiUrl,
    super.parseResponse,
    super.isUtc,
  });

  static final Random _random = Random.secure();

  @override
  String get endpoint => '$server:$port';

  /// Retrieves the current [DateTime] from the configured NTP server.
  ///
  /// Throws an [NtpException] if the hostname cannot be resolved or the
  /// server refuses to serve, and an [NtpTimeoutException] if nothing answers
  /// within [timeout] seconds.
  @override
  Future<DateTime> now() async => (await query()).dateTime;

  /// Queries the configured NTP server and returns a full [NtpResponse]
  /// with RFC 5905 telemetry.
  ///
  /// When [samples] > 1, performs a multi-sample burst and selects the
  /// measurement with the lowest round-trip delay (RFC 5905 clock filter).
  /// The burst stops at the first failed exchange, so an unreachable server
  /// or a Kiss-o'-Death reply costs a single request.
  @override
  Future<NtpResponse> query({int samples = 1}) async {
    final addresses = await _resolveAddresses();
    final best = await _measure(addresses, samples);
    return best.toResponse(server: server, isUtc: isUtc);
  }

  /// Measures against the first address of [addresses] that can be reached.
  ///
  /// Only a local socket failure (typically an address family without a
  /// route on this network) moves on to the next address. A timeout or a
  /// refusal from the server is final, so timeouts are never multiplied.
  Future<NtpMeasurement> _measure(
    List<InternetAddress> addresses,
    int samples,
  ) async {
    for (final address in addresses.take(addresses.length - 1)) {
      try {
        return await measureBest(samples, () => _exchange(address));
      } on NtpException catch (e) {
        if (e.cause is! SocketException) rethrow;
      }
    }
    return measureBest(samples, () => _exchange(addresses.last));
  }

  /// Performs one request/response exchange with [address].
  Future<NtpMeasurement> _exchange(InternetAddress address) async {
    final RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(
        address.type == InternetAddressType.IPv6
            ? InternetAddress.anyIPv6
            : InternetAddress.anyIPv4,
        0,
      );
    } on SocketException catch (e) {
      throw NtpException('Could not bind UDP socket', cause: e);
    }

    final request = packet.buildNtpRequest(_random);
    final completer = Completer<NtpMeasurement>();
    final rttWatch = Stopwatch();
    var originateMicros = 0;

    final subscription = socket.listen(
      (event) {
        if (event != RawSocketEvent.read) return;

        // Drain every datagram queued in the OS buffer, so that a truncated
        // or spoofed packet cannot stall a valid reply behind it.
        while (!completer.isCompleted) {
          final datagram = socket.receive();
          if (datagram == null) break;

          final elapsedMicros = rttWatch.elapsedMicroseconds;
          if (datagram.port != port ||
              !_sameAddress(datagram.address, address)) {
            continue; // Not sent by the server we queried.
          }

          try {
            final measurement = packet.decodeNtpResponse(
              datagram.data,
              request: request,
              originateMicros: originateMicros,
              elapsedMicros: elapsedMicros,
            );
            if (measurement != null) completer.complete(measurement);
          } on NtpException catch (e, stackTrace) {
            completer.completeError(e, stackTrace);
          }
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.completeError(
            const NtpException('Socket closed before response was received'),
          );
        }
      },
    );

    try {
      originateMicros = DateTime.now().microsecondsSinceEpoch;
      rttWatch.start();
      if (socket.send(request, address, port) <= 0) {
        throw NtpException('Failed to send UDP packet to $server:$port');
      }

      final limit = Duration(seconds: timeout);
      return await completer.future.timeout(
        limit,
        onTimeout: () => throw NtpTimeoutException(
          'Timeout while contacting the NTP server $server:$port',
          duration: limit,
        ),
      );
    } on SocketException catch (e) {
      throw NtpException('UDP exchange with $server:$port failed', cause: e);
    } finally {
      await subscription.cancel();
      socket.close();
    }
  }

  /// Resolves [server] to the addresses worth trying: the first IPv4 address
  /// and the first IPv6 address, in that order. A literal IP skips DNS.
  Future<List<InternetAddress>> _resolveAddresses() async {
    final literal = InternetAddress.tryParse(server);
    if (literal != null) return [literal];

    final limit = Duration(seconds: timeout);
    final List<InternetAddress> resolved;
    try {
      resolved = await InternetAddress.lookup(server).timeout(limit);
    } on TimeoutException {
      throw NtpTimeoutException(
        'DNS lookup timeout for $server',
        duration: limit,
      );
    } on SocketException catch (e) {
      throw NtpException(
        'Unable to resolve NTP server address $server',
        cause: e,
      );
    }

    InternetAddress? first(InternetAddressType type) =>
        resolved.where((address) => address.type == type).firstOrNull;
    final ipv4 = first(InternetAddressType.IPv4);
    final ipv6 = first(InternetAddressType.IPv6);
    final candidates = [if (ipv4 != null) ipv4, if (ipv6 != null) ipv6];
    if (candidates.isEmpty) {
      throw NtpException('Unable to resolve NTP server address $server');
    }
    return candidates;
  }

  static bool _sameAddress(InternetAddress a, InternetAddress b) {
    final rawA = a.rawAddress;
    final rawB = b.rawAddress;
    if (rawA.length != rawB.length) return false;
    for (var i = 0; i < rawA.length; i++) {
      if (rawA[i] != rawB[i]) return false;
    }
    return true;
  }

  /// Builds a 48-byte NTP client request packet (RFC 5905).
  ///
  /// Since 1.6.0 the Transmit Timestamp carries a random 64-bit nonce and
  /// [originateTime] is ignored.
  @visibleForTesting
  static Uint8List buildNtpPacket([DateTime? originateTime]) =>
      packet.buildNtpRequest(_random);

  /// Writes an NTP 64-bit timestamp into [data] starting at [offset] using
  /// pure 64-bit integer arithmetic.
  @visibleForTesting
  static void writeNtpTimestamp(ByteData data, int offset, DateTime time) =>
      packet.writeNtpTimestamp(data, offset, time);

  /// Verifies that the Origin Timestamp in the response (bytes 24-31) matches
  /// the Transmit Timestamp sent in the request (bytes 40-47).
  @visibleForTesting
  static bool matchesOriginTimestamp(Uint8List response, Uint8List request) =>
      packet.matchesOriginTimestamp(response, request);

  /// Parses the NTP server's response and extracts the Origin (T1), Receive
  /// (T2), and Transmit (T3) timestamps, with RFC 4330 Era 1 (2036 rollover)
  /// support.
  @visibleForTesting
  static ({
    DateTime originTimestamp,
    DateTime receiveTimestamp,
    DateTime transmitTimestamp,
  }) parseNtpTimestamps(Uint8List data) => packet.parseNtpTimestamps(data);
}
