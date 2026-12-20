/// HTTP-based NTP client implementation for Web and WASM environments.
library;

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';
import 'package:ntp_dart/src/clients/ntp_base.dart';
import 'package:ntp_dart/src/ntp_exception.dart';
import 'package:ntp_dart/src/ntp_response.dart';
import 'package:ntp_dart/src/protocol/http_time_parser.dart';
import 'package:ntp_dart/src/protocol/ntp_measurement.dart';

/// A web-based implementation of an NTP (Network Time Protocol) client.
///
/// Browsers cannot open UDP sockets, so this implementation reads the server
/// time from an HTTP endpoint instead.
///
/// By default it queries the Cloudflare trace endpoint, which allows
/// cross-origin requests. Set [apiUrl] to use another endpoint: it must send
/// CORS headers, otherwise the browser blocks the response. Without a custom
/// [parseResponse], the body is read as an RFC 1123 date, a Cloudflare trace
/// (`ts=...`), a Unix timestamp or an ISO-8601 string.
///
/// HTTP time sources usually report whole seconds. In that case the client
/// assumes the middle of the second (+500 ms), which removes the truncation
/// bias and bounds the error to half a second. Expect an accuracy of a few
/// hundred milliseconds on the web, against a few milliseconds over UDP.
class NtpClient extends NtpBase {
  /// Creates a new [NtpClient] instance with optional configuration parameters.
  ///
  /// Although [server] and [port] are accepted for API compatibility with
  /// other platforms, they are ignored in this web implementation.
  /// [timeout] is used as the HTTP request timeout.
  const NtpClient({
    super.server,
    super.port,
    super.timeout,
    super.apiUrl,
    super.parseResponse,
    super.isUtc,
  });

  /// The default time endpoint. It sends `Access-Control-Allow-Origin: *`.
  static const String _defaultApiUrl =
      'https://www.cloudflare.com/cdn-cgi/trace';

  /// Assumed position, inside the second, of a time reported in whole seconds.
  static const int _wholeSecondMidpointMicros = 500000;

  @override
  String get endpoint => apiUrl ?? _defaultApiUrl;

  /// Fetches the current server time from the configured HTTP API.
  @override
  Future<DateTime> now() async => (await query()).dateTime;

  /// Queries the configured HTTP time endpoint and returns a full
  /// [NtpResponse].
  ///
  /// When [samples] > 1, performs multiple HTTP requests and selects the
  /// measurement with the lowest round-trip delay. The burst stops at the
  /// first failed request.
  @override
  Future<NtpResponse> query({int samples = 1}) async {
    final uri = Uri.parse(endpoint);
    final best = await measureBest(samples, () => _fetch(uri));
    return best.toResponse(server: uri.toString(), isUtc: isUtc);
  }

  /// Performs one HTTP request and measures the offset around it.
  Future<NtpMeasurement> _fetch(Uri uri) async {
    final limit = Duration(seconds: timeout);
    final rttWatch = Stopwatch()..start();

    final http.Response response;
    try {
      response = await http.get(uri).timeout(limit);
    } on TimeoutException {
      throw NtpTimeoutException(
        'Timeout fetching time from $uri',
        duration: limit,
      );
    } on http.ClientException catch (e) {
      throw NtpException('Failed to fetch time from $uri', cause: e);
    }

    final rttMicros = rttWatch.elapsedMicroseconds;
    final arrivalMicros = DateTime.now().microsecondsSinceEpoch;

    if (response.statusCode != 200) {
      throw NtpException(
        'Error ${response.statusCode}: failed to fetch time from $uri',
      );
    }

    // The server stamped its time, on average, half a round trip ago.
    final serverMicros = _readServerMicros(response) + rttMicros ~/ 2;
    return NtpMeasurement(
      offsetMicros: serverMicros - arrivalMicros,
      rttMicros: rttMicros,
      referenceId: 'WEB',
    );
  }

  /// Extracts the server time from [response], in microseconds since epoch.
  int _readServerMicros(http.Response response) {
    final parser = parseResponse;
    try {
      if (parser != null) {
        return parser(response).microsecondsSinceEpoch;
      }
      final parsed = parseHttpTime(
        response.body,
        dateHeader: response.headers['date'],
      );
      return parsed.time.microsecondsSinceEpoch +
          (parsed.wholeSeconds ? _wholeSecondMidpointMicros : 0);
    } on Object catch (e) {
      throw NtpException('Error parsing time from API', cause: e);
    }
  }

  /// Parses an HTTP-date (RFC 1123), Cloudflare trace (`ts=...`), Unix
  /// timestamp or ISO-8601 string into a UTC [DateTime] without external
  /// dependencies.
  ///
  /// Falls back to [dateHeader] (the HTTP `Date` header) when [body] holds
  /// none of these formats. Throws a [FormatException] otherwise.
  @visibleForTesting
  static DateTime parseWebDateString(String body, {String? dateHeader}) =>
      parseHttpTime(body, dateHeader: dateHeader).time;
}
