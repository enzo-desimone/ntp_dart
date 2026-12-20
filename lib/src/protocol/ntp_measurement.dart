/// A single clock measurement and the sampling logic shared by every client.
library;

import 'package:ntp_dart/src/ntp_response.dart';

/// One clock offset measurement taken against a time source.
class NtpMeasurement {
  /// Creates a measurement. Protocol fields default to "unspecified".
  const NtpMeasurement({
    required this.offsetMicros,
    required this.rttMicros,
    this.stratum = 0,
    this.leapIndicator = 0,
    this.referenceId,
    this.rootDelayMicros = 0,
    this.rootDispersionMicros = 0,
  });

  /// Server time minus local time, in microseconds.
  final int offsetMicros;

  /// Net round-trip delay, in microseconds.
  final int rttMicros;

  /// Server stratum (`0` when the source is not an NTP server).
  final int stratum;

  /// Leap indicator reported by the server.
  final int leapIndicator;

  /// Reference identifier reported by the server.
  final String? referenceId;

  /// Root delay, in microseconds.
  final int rootDelayMicros;

  /// Root dispersion, in microseconds.
  final int rootDispersionMicros;

  /// Converts the measurement into a public [NtpResponse].
  ///
  /// The corrected time is computed here, as late as possible, so that no
  /// asynchronous cleanup can delay it after the offset was measured.
  NtpResponse toResponse({required String server, required bool isUtc}) {
    final offset = Duration(microseconds: offsetMicros);
    final corrected = DateTime.now().add(offset);
    return NtpResponse(
      dateTime: isUtc ? corrected.toUtc() : corrected.toLocal(),
      offset: offset,
      roundTripDelay: Duration(microseconds: rttMicros),
      server: server,
      stratum: stratum,
      leapIndicator: leapIndicator,
      referenceId: referenceId,
      rootDelay: Duration(microseconds: rootDelayMicros),
      rootDispersion: Duration(microseconds: rootDispersionMicros),
    );
  }
}

/// Takes up to [samples] measurements with [measure] and returns the one with
/// the lowest round-trip delay (the RFC 5905 clock filter criterion).
///
/// The burst ends at the first failed measurement, so an unreachable or
/// refusing server costs a single timeout instead of one per sample: if the
/// first measurement fails its error is rethrown, otherwise the best
/// measurement collected so far is returned.
Future<NtpMeasurement> measureBest(
  int samples,
  Future<NtpMeasurement> Function() measure,
) async {
  if (samples < 1) {
    throw RangeError.range(samples, 1, null, 'samples');
  }

  var best = await measure();
  for (var i = 1; i < samples; i++) {
    final NtpMeasurement sample;
    try {
      sample = await measure();
    } on Exception {
      break;
    }
    if (sample.rttMicros < best.rttMicros) {
      best = sample;
    }
  }
  return best;
}
