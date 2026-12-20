/// NTP packet encoding, validation and decoding (RFC 5905 / RFC 4330).
///
/// Everything here is a pure function of its arguments, so the protocol logic
/// can be tested without opening a socket. The arithmetic relies on 64-bit
/// integers and is therefore only used on native platforms.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:ntp_dart/src/ntp_exception.dart';
import 'package:ntp_dart/src/protocol/ntp_measurement.dart';

/// Length in bytes of an NTP packet without extension fields.
const int ntpPacketLength = 48;

/// Seconds between the NTP epoch (1900) and the Unix epoch (1970).
const int _ntpEpochOffset = 2208988800;

const int _microsPerSecond = 1000000;
const int _twoPow32 = 0x100000000;

/// LI = 0 (no warning), VN = 3, Mode = 3 (client).
const int _clientHeader = 0x1B;
const int _modeServer = 4;
const int _leapUnsynchronized = 3;
const int _maxStratum = 15;

const int _rootDelayOffset = 4;
const int _rootDispersionOffset = 8;
const int _referenceIdOffset = 12;
const int _originOffset = 24;
const int _receiveOffset = 32;
const int _transmitOffset = 40;
const int _timestampLength = 8;

/// Builds a 48-byte client request.
///
/// The Transmit Timestamp carries a random 64-bit nonce instead of the local
/// time. The server echoes it back as Origin Timestamp, which lets
/// [decodeNtpResponse] reject spoofed or stale replies without revealing the
/// client clock. The real transmit time is kept locally by the caller.
Uint8List buildNtpRequest(Random random) {
  final packet = Uint8List(ntpPacketLength);
  packet[0] = _clientHeader;
  for (var i = 0; i < _timestampLength; i++) {
    packet[_transmitOffset + i] = random.nextInt(256);
  }
  // An all-zero timestamp means "unknown" in NTP; never use it as a nonce.
  packet[_transmitOffset + _timestampLength - 1] |= 1;
  return packet;
}

/// Writes [time] as a 64-bit NTP timestamp into [data] at [offset].
void writeNtpTimestamp(ByteData data, int offset, DateTime time) {
  final microsSinceUnix = time.microsecondsSinceEpoch;
  // `%` is always non-negative, so this is a floor division: instants before
  // 1970 keep the right second.
  final microsRemainder = microsSinceUnix % _microsPerSecond;
  final secondsSinceUnix =
      (microsSinceUnix - microsRemainder) ~/ _microsPerSecond;

  final ntpSeconds = (secondsSinceUnix + _ntpEpochOffset) & 0xFFFFFFFF;
  final fraction = ((microsRemainder * _twoPow32) + _microsPerSecond ~/ 2) ~/
      _microsPerSecond;

  data
    ..setUint32(offset, ntpSeconds)
    ..setUint32(offset + 4, fraction & 0xFFFFFFFF);
}

/// Reads the 64-bit NTP timestamp at [offset] as microseconds since the Unix
/// epoch. Returns `0` for the all-zero ("unknown") timestamp.
///
/// Seconds below the 1970 pivot are read as NTP Era 1 (2036–2104), which
/// handles the 2036 rollover as described in RFC 4330.
int readNtpTimestampMicros(ByteData data, int offset) {
  final ntpSeconds = data.getUint32(offset);
  final fraction = data.getUint32(offset + 4);
  if (ntpSeconds == 0 && fraction == 0) {
    return 0;
  }

  final unixSeconds = ntpSeconds >= _ntpEpochOffset
      ? ntpSeconds - _ntpEpochOffset
      : ntpSeconds + _twoPow32 - _ntpEpochOffset;
  final micros = ((fraction * _microsPerSecond) + _twoPow32 ~/ 2) ~/ _twoPow32;
  return unixSeconds * _microsPerSecond + micros;
}

/// Whether the Origin Timestamp of [response] (bytes 24–31) equals the
/// Transmit Timestamp of [request] (bytes 40–47).
bool matchesOriginTimestamp(Uint8List response, Uint8List request) {
  if (response.length < _originOffset + _timestampLength ||
      request.length < ntpPacketLength) {
    return false;
  }
  for (var i = 0; i < _timestampLength; i++) {
    if (response[_originOffset + i] != request[_transmitOffset + i]) {
      return false;
    }
  }
  return true;
}

/// Extracts the Origin, Receive and Transmit timestamps of a server packet.
({
  DateTime originTimestamp,
  DateTime receiveTimestamp,
  DateTime transmitTimestamp,
}) parseNtpTimestamps(Uint8List data) {
  if (data.length < ntpPacketLength) {
    throw NtpException(
      'Malformed NTP response packet: length is ${data.length}',
    );
  }
  final view = ByteData.sublistView(data);
  DateTime read(int offset) => DateTime.fromMicrosecondsSinceEpoch(
        readNtpTimestampMicros(view, offset),
        isUtc: true,
      );

  return (
    originTimestamp: read(_originOffset),
    receiveTimestamp: read(_receiveOffset),
    transmitTimestamp: read(_transmitOffset),
  );
}

/// Validates a datagram received in reply to [request] and turns it into a
/// measurement.
///
/// [originateMicros] is the local time at which the request was sent and
/// [elapsedMicros] the monotonic time elapsed until the reply arrived.
///
/// Returns `null` when the datagram is not a valid reply to this request and
/// must be ignored (truncated, not a server packet, origin mismatch, missing
/// transmit timestamp). Throws an [NtpException] when the server did answer
/// but refuses to serve or is not synchronized.
NtpMeasurement? decodeNtpResponse(
  Uint8List data, {
  required Uint8List request,
  required int originateMicros,
  required int elapsedMicros,
}) {
  if (data.length < ntpPacketLength) return null;
  if (data[0] & 0x07 != _modeServer) return null;
  if (!matchesOriginTimestamp(data, request)) return null;

  final stratum = data[1];
  if (stratum == 0) {
    throw NtpKissOfDeathException(_asciiReferenceId(data));
  }
  if (stratum > _maxStratum) {
    throw NtpException('NTP server is unsynchronized (stratum: $stratum)');
  }
  final leapIndicator = data[0] >> 6;
  if (leapIndicator == _leapUnsynchronized) {
    throw const NtpException(
      'NTP server clock is unsynchronized (leap indicator: 3)',
    );
  }

  final view = ByteData.sublistView(data);
  final transmitMicros = readNtpTimestampMicros(view, _transmitOffset);
  if (transmitMicros == 0) return null;

  // SNTP servers may omit the Receive Timestamp: fall back to Transmit.
  final rawReceiveMicros = readNtpTimestampMicros(view, _receiveOffset);
  final receiveMicros =
      rawReceiveMicros == 0 ? transmitMicros : rawReceiveMicros;
  final destinationMicros = originateMicros + elapsedMicros;

  final serverProcessingMicros = max(0, transmitMicros - receiveMicros);
  return NtpMeasurement(
    offsetMicros: ((receiveMicros - originateMicros) +
            (transmitMicros - destinationMicros)) ~/
        2,
    rttMicros: max(0, elapsedMicros - serverProcessingMicros),
    stratum: stratum,
    leapIndicator: leapIndicator,
    referenceId: stratum == 1
        ? _asciiReferenceId(data)
        : data.sublist(_referenceIdOffset, _referenceIdOffset + 4).join('.'),
    rootDelayMicros: _shortFormatMicros(view.getInt32(_rootDelayOffset)),
    rootDispersionMicros:
        _shortFormatMicros(view.getUint32(_rootDispersionOffset)),
  );
}

/// Converts an NTP short format value (16-bit seconds, 16-bit fraction) into
/// microseconds.
int _shortFormatMicros(int raw) => (raw * _microsPerSecond) ~/ 65536;

/// Reads the Reference Identifier as printable ASCII (kiss codes and
/// stratum 1 source names such as `GPS` or `GOOG`).
String _asciiReferenceId(Uint8List data) {
  return String.fromCharCodes(
    data
        .sublist(_referenceIdOffset, _referenceIdOffset + 4)
        .where((byte) => byte > 0x20 && byte <= 0x7E),
  );
}
