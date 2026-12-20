/// Base class for platform-specific NTP (Network Time Protocol) clients.
///
/// This abstract class defines the common configuration parameters and
/// interface for retrieving the current time from a time source.
/// Concrete implementations (UDP sockets on mobile/desktop/server, HTTP APIs
/// on the web) extend this class.
library;

import 'package:http/http.dart' as http;
import 'package:ntp_dart/src/ntp_response.dart';
import 'package:ntp_dart/src/protocol/ntp_measurement.dart';

/// Signature of the callback that extracts the server time from the response
/// of a custom HTTP time endpoint.
typedef NtpResponseParser = DateTime Function(http.Response response);

/// Abstract base class for NTP client implementations across platforms.
abstract class NtpBase {
  /// Creates a new [NtpBase] instance with optional configuration parameters.
  ///
  /// All parameters are optional and have sensible defaults:
  /// - [server] defaults to `'pool.ntp.org'`
  /// - [port] defaults to `123`
  /// - [timeout] defaults to `5` seconds
  /// - [isUtc] defaults to `false`
  ///
  /// [parseResponse] requires [apiUrl]. [apiUrl] alone is allowed: the
  /// response is then read with the built-in parser.
  const NtpBase({
    this.server = 'pool.ntp.org',
    this.port = 123,
    this.timeout = 5,
    this.apiUrl,
    this.parseResponse,
    this.isUtc = false,
  })  : assert(port > 0 && port <= 65535, 'Port must be between 1 and 65535.'),
        assert(timeout > 0, 'Timeout must be greater than 0 seconds.'),
        assert(
          parseResponse == null || apiUrl != null,
          'parseResponse requires apiUrl.',
        );

  /// The hostname or IP address of the NTP server to query.
  ///
  /// Defaults to `'pool.ntp.org'`, which is a publicly accessible NTP pool.
  /// Ignored on the web, where the time comes from [apiUrl].
  final String server;

  /// The UDP port used to communicate with the NTP server.
  ///
  /// Defaults to `123`, the standard port for NTP. Ignored on the web.
  final int port;

  /// The timeout in seconds of a single request to the time source.
  ///
  /// When it expires the client throws a `TimeoutException`.
  final int timeout;

  /// The URL of the HTTP time endpoint to query (Web only).
  ///
  /// The endpoint must allow cross-origin requests (CORS). On native
  /// platforms this value is ignored and the time always comes from [server]
  /// over UDP.
  final String? apiUrl;

  /// A function to parse the response of [apiUrl] (Web only).
  ///
  /// When omitted, the built-in parser reads RFC 1123 dates, Cloudflare trace
  /// output, Unix timestamps and ISO-8601 strings.
  final NtpResponseParser? parseResponse;

  /// Whether to return the time in UTC (true) or local time (false).
  ///
  /// Defaults to `false` (Local Time).
  final bool isUtc;

  /// Identifies the time source this client actually queries.
  ///
  /// Two clients with the same endpoint query the same source, whatever their
  /// other parameters are.
  String get endpoint => apiUrl ?? '$server:$port';

  /// Retrieves the current [DateTime] from the configured time source.
  Future<DateTime> now();

  /// Queries the configured time source and returns a full [NtpResponse]
  /// containing telemetry such as clock offset and round-trip delay.
  ///
  /// When [samples] > 1, takes several measurements and returns the one with
  /// the lowest round-trip delay (RFC 5905 clock filter). The burst stops at
  /// the first failed measurement.
  ///
  /// This default implementation measures around [now]; the platform clients
  /// override it with the real protocol exchange.
  Future<NtpResponse> query({int samples = 1}) async {
    final best = await measureBest(samples, _measureAroundNow);
    return best.toResponse(server: apiUrl ?? server, isUtc: isUtc);
  }

  Future<NtpMeasurement> _measureAroundNow() async {
    final watch = Stopwatch()..start();
    final serverTime = await now();
    return NtpMeasurement(
      offsetMicros: serverTime.difference(DateTime.now()).inMicroseconds,
      rttMicros: watch.elapsedMicroseconds,
    );
  }
}
