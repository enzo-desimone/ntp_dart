/// Parsing of the time payloads returned by HTTP time endpoints.
library;

/// A parsed HTTP time payload.
///
/// [wholeSeconds] is `true` when the source only reported whole seconds, which
/// means the real server time lies anywhere within the following second.
typedef HttpTime = ({DateTime time, bool wholeSeconds});

const Map<String, int> _months = <String, int>{
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

/// RFC 1123 HTTP-date, e.g. `Wed, 14 Oct 2026 08:00:00 GMT`.
final RegExp _rfc1123 = RegExp(
  r'^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+(?:GMT|UTC)$',
);

/// The `ts=` line of a Cloudflare trace, e.g. `ts=1760428800.123`.
final RegExp _cloudflareTrace = RegExp(
  r'(?:^|\n)ts=(\d+)(?:\.(\d+))?(?:\r?\n|$)',
);

/// A bare Unix timestamp in seconds (10 digits, optional fraction).
final RegExp _unixSeconds = RegExp(r'^(\d{10})(?:\.(\d+))?$');

/// A bare Unix timestamp in milliseconds (13 digits).
final RegExp _unixMillis = RegExp(r'^\d{13}$');

/// ISO-8601 date and time; group 1 is the fraction, group 2 the zone.
final RegExp _iso8601 = RegExp(
  r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(?::\d{2}(?:[.,](\d+))?)?\s?(Z|[+-]\d{2}(?::?\d{2})?)?$',
  caseSensitive: false,
);

/// Parses the [body] of an HTTP time endpoint into a UTC [DateTime].
///
/// Supported formats, tried in order: RFC 1123 HTTP-date, Cloudflare trace
/// (`ts=...`), bare Unix timestamp (seconds or milliseconds) and ISO-8601.
/// An ISO-8601 string without a zone designator is read as UTC. When the body
/// holds none of these, the HTTP `Date` header ([dateHeader]) is used.
///
/// Throws a [FormatException] if no supported format is found.
HttpTime parseHttpTime(String body, {String? dateHeader}) {
  final text = body.trim().replaceAll('"', '');
  final parsed = _parseRfc1123(text) ??
      _parseCloudflareTrace(text) ??
      _parseUnixTimestamp(text) ??
      _parseIso8601(text) ??
      (dateHeader == null ? null : _parseRfc1123(dateHeader.trim()));
  if (parsed == null) {
    throw FormatException('Unsupported time format', body);
  }
  return parsed;
}

HttpTime? _parseRfc1123(String text) {
  final match = _rfc1123.firstMatch(text);
  final month = _months[match?.group(2)?.toLowerCase()];
  if (match == null || month == null) return null;

  final day = int.parse(match.group(1)!);
  final hour = int.parse(match.group(4)!);
  final minute = int.parse(match.group(5)!);
  final second = int.parse(match.group(6)!);
  if (day < 1 || day > 31 || hour > 23 || minute > 59 || second > 60) {
    return null;
  }
  return (
    time: DateTime.utc(
      int.parse(match.group(3)!),
      month,
      day,
      hour,
      minute,
      second,
    ),
    wholeSeconds: true,
  );
}

HttpTime? _parseCloudflareTrace(String text) {
  final match = _cloudflareTrace.firstMatch(text);
  if (match == null) return null;
  return _fromUnixSeconds(match.group(1)!, match.group(2));
}

HttpTime? _parseUnixTimestamp(String text) {
  final seconds = _unixSeconds.firstMatch(text);
  if (seconds != null) {
    return _fromUnixSeconds(seconds.group(1)!, seconds.group(2));
  }
  if (_unixMillis.hasMatch(text)) {
    final millis = int.parse(text);
    return (
      time: DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true),
      wholeSeconds: millis % 1000 == 0,
    );
  }
  return null;
}

HttpTime? _parseIso8601(String text) {
  final match = _iso8601.firstMatch(text);
  if (match == null) return null;

  // A time without zone designator would be read as device-local time.
  final time = DateTime.tryParse(match.group(2) == null ? '${text}Z' : text);
  if (time == null) return null;
  return (time: time.toUtc(), wholeSeconds: _isZero(match.group(1)));
}

HttpTime _fromUnixSeconds(String seconds, String? fraction) {
  final micros = int.parse((fraction ?? '').padRight(6, '0').substring(0, 6));
  return (
    time: DateTime.fromMicrosecondsSinceEpoch(
      int.parse(seconds) * 1000000 + micros,
      isUtc: true,
    ),
    wholeSeconds: _isZero(fraction),
  );
}

/// Whether a fractional-seconds group is missing or made only of zeros.
bool _isZero(String? fraction) =>
    fraction == null || fraction.replaceAll('0', '').isEmpty;
