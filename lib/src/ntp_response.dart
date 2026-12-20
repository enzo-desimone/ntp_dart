/// Telemetry model for NTP synchronization responses.
library;

/// Represents a detailed response from a time synchronization query.
///
/// Contains the compensated [dateTime] along with RFC 5905 telemetry such as
/// [offset], [roundTripDelay], [stratum], [leapIndicator], [rootDelay],
/// [rootDispersion], and [referenceId].
///
/// The protocol fields are only meaningful when the response comes from a real
/// NTP server. For HTTP time sources and for offsets restored from storage
/// [stratum] is `0` (unspecified) and [referenceId] is `'WEB'` or `'CACH'`.
class NtpResponse {
  /// Creates an immutable [NtpResponse] instance.
  const NtpResponse({
    required this.dateTime,
    required this.offset,
    required this.roundTripDelay,
    required this.server,
    this.stratum = 0,
    this.leapIndicator = 0,
    this.referenceId,
    this.rootDelay = Duration.zero,
    this.rootDispersion = Duration.zero,
  });

  /// The accurate, latency-compensated time.
  final DateTime dateTime;

  /// The clock offset between the server and the local device clock
  /// (`serverTime - localTime`).
  final Duration offset;

  /// The net network round-trip delay.
  final Duration roundTripDelay;

  /// The server hostname, IP, or API endpoint that provided the response.
  final String server;

  /// The NTP server stratum level (1 = primary reference, 2–15 = secondary).
  ///
  /// `0` means unspecified: the time did not come from an NTP server.
  final int stratum;

  /// The leap second indicator (0 = no warning, 1 = +1s, 2 = -1s).
  final int leapIndicator;

  /// The 4-character ASCII reference identifier (for stratum 1, e.g. `'GOOG'`,
  /// `'GPS'`) or IPv4 reference address string (for stratum >= 2).
  final String? referenceId;

  /// The total round-trip delay to the primary reference source.
  final Duration rootDelay;

  /// The maximum error relative to the primary reference source.
  final Duration rootDispersion;

  /// Returns a copy of this response with the given fields replaced.
  NtpResponse copyWith({
    DateTime? dateTime,
    Duration? offset,
    Duration? roundTripDelay,
    String? server,
    int? stratum,
    int? leapIndicator,
    String? referenceId,
    Duration? rootDelay,
    Duration? rootDispersion,
  }) {
    return NtpResponse(
      dateTime: dateTime ?? this.dateTime,
      offset: offset ?? this.offset,
      roundTripDelay: roundTripDelay ?? this.roundTripDelay,
      server: server ?? this.server,
      stratum: stratum ?? this.stratum,
      leapIndicator: leapIndicator ?? this.leapIndicator,
      referenceId: referenceId ?? this.referenceId,
      rootDelay: rootDelay ?? this.rootDelay,
      rootDispersion: rootDispersion ?? this.rootDispersion,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NtpResponse &&
          other.dateTime == dateTime &&
          other.offset == offset &&
          other.roundTripDelay == roundTripDelay &&
          other.server == server &&
          other.stratum == stratum &&
          other.leapIndicator == leapIndicator &&
          other.referenceId == referenceId &&
          other.rootDelay == rootDelay &&
          other.rootDispersion == rootDispersion;

  @override
  int get hashCode => Object.hash(
        dateTime,
        offset,
        roundTripDelay,
        server,
        stratum,
        leapIndicator,
        referenceId,
        rootDelay,
        rootDispersion,
      );

  @override
  String toString() =>
      'NtpResponse(dateTime: $dateTime, offset: ${offset.inMicroseconds}µs, '
      'rtt: ${roundTripDelay.inMicroseconds}µs, server: $server, '
      'stratum: $stratum, refId: $referenceId)';
}
