/// Synchronized NTP time caching, failover, streaming, and tamper detection.
library;

import 'dart:async';

import 'package:meta/meta.dart';
import 'package:ntp_dart/src/clients/ntp_base.dart';
import 'package:ntp_dart/src/clients/ntp_client.dart';
import 'package:ntp_dart/src/ntp_exception.dart';
import 'package:ntp_dart/src/ntp_response.dart';
import 'package:ntp_dart/src/ntp_server.dart';

/// How far the cached offset can be trusted right now.
enum _CacheState {
  /// No network synchronization backs the offset (never synced, or restored).
  missing,

  /// Synchronized, within the sync interval, device clocks consistent.
  fresh,

  /// Synchronized, but older than the sync interval.
  expired,

  /// The wall clock ran ahead of the monotonic clock: the device was
  /// suspended or the clock was moved forward. Only a new sync can tell.
  suspect,
}

/// The wall-clock and monotonic readings taken when the offset was last
/// validated, plus the age the network sync had at that moment.
class _Anchor {
  const _Anchor({
    required this.wall,
    required this.monotonic,
    this.syncAge = Duration.zero,
  });

  final DateTime wall;
  final Duration monotonic;
  final Duration syncAge;
}

/// The settings of one synchronization attempt.
typedef _SyncRequest = ({
  List<String> servers,
  int port,
  int timeout,
  int samples,
});

/// A static class to manage accurate time using NTP/HTTP synchronization and
/// local caching.
///
/// A successful synchronization stores the offset between the server and the
/// device clock; every later read is the device clock plus that offset, with
/// no network access until [syncInterval] has passed.
///
/// The server-related arguments accepted by [now], [nowSync], [query] and
/// [stream] only choose which source is contacted *when a synchronization is
/// needed*: the cache is shared, so a fresh cache is returned whatever server
/// is named. Call [configure] once at startup to set them for every call.
///
/// ## Clock changes
///
/// The cache is cross-checked against a monotonic clock on every read:
///
/// - If the device clock moved **backwards**, the change is certain. The time
///   stays correct (it is recomputed from the monotonic clock), [isTampered]
///   becomes `true` and [onClockTampered] emits.
/// - If the device clock ran **ahead** of the monotonic clock, either the
///   clock was moved forward or the device was merely suspended (on Android
///   and Linux the monotonic clock stops during sleep). The cache is then no
///   longer trusted ([isSynchronized] is `false`) and the next synchronization
///   settles it: [onClockTampered] emits only if the clock really changed.
///
/// Differences below two seconds, plus a 0.05% allowance for the drift
/// accumulated since the last synchronization, are ignored.
///
/// While offline a forward change cannot be told apart from a suspension, so
/// [now] keeps returning device time plus the last offset. Code that must not
/// accept that should call [now] with `allowFallback: false`, or check
/// [isSynchronized].
class AccurateTime {
  // Private constructor to prevent instantiation.
  AccurateTime._();

  /// Base divergence tolerated between wall-clock and monotonic elapsed time
  /// before assuming the system clock jumped or the device slept.
  static const Duration _maxClockSkew = Duration(seconds: 2);

  /// Worst-case drift between a disciplined wall clock and a free-running
  /// monotonic clock, as a divisor of the elapsed time (500 ppm, the maximum
  /// rate at which an operating system slews its clock).
  static const int _driftDivisor = 2000;

  static const Duration _defaultSyncInterval = Duration(minutes: 60);
  static const Duration _defaultRetryCooldown = Duration(seconds: 15);
  static const int _defaultPort = 123;
  static const int _defaultTimeout = 5;

  // --- Clocks -------------------------------------------------------------

  static final Stopwatch _stopwatch = Stopwatch()..start();
  static Duration _stopwatchElapsed() => _stopwatch.elapsed;

  static DateTime Function() _wallClock = DateTime.now;
  static Duration Function() _monotonicClock = _stopwatchElapsed;

  // --- Configuration ------------------------------------------------------

  static String _primaryHost = NtpServer.google.host;
  static List<String> _fallbackHosts = const [];
  static int _port = _defaultPort;
  static int _timeout = _defaultTimeout;
  static int _samples = 1;
  static String? _apiUrl;
  static NtpResponseParser? _parseResponse;
  static Duration _syncInterval = _defaultSyncInterval;
  static Duration _retryCooldown = _defaultRetryCooldown;

  // --- Cache --------------------------------------------------------------

  /// The offset currently applied to the device clock.
  static Duration? _cachedOffset;

  /// The telemetry of the last successful synchronization.
  static NtpResponse? _lastSyncDetails;

  /// The local time of the last successful synchronization.
  static DateTime? _lastSyncTime;

  /// Clock readings backing [_cachedOffset]; `null` without a network sync.
  static _Anchor? _anchor;

  /// Whether a backward clock change was proven since the last sync.
  static bool _tampered = false;

  static DateTime? _lastFailedAttempt;
  static Duration? _lastFailedMonotonic;
  static Object? _lastSyncError;

  /// Incremented by [clearCache] to discard the result of in-flight syncs.
  static int _generation = 0;

  /// The in-flight synchronization, if any.
  static Future<NtpResponse>? _ongoingSync;

  static final StreamController<Duration> _tamperController =
      StreamController<Duration>.broadcast();

  /// Factory function to create an [NtpClient] instance, used to inject
  /// mock/stub clients during unit testing.
  @visibleForTesting
  static NtpClient Function({
    String server,
    int port,
    int timeout,
    bool isUtc,
  })? ntpClientFactory;

  // --- Configuration API --------------------------------------------------

  /// Sets the defaults used by [now], [nowSync], [query] and [stream] when the
  /// corresponding argument is not passed to them.
  ///
  /// Arguments that are omitted keep their current value.
  ///
  /// - [server] / [customServer]: the primary NTP server ([customServer] wins).
  /// - [fallbackServers] / [customFallbackServers]: servers tried in order
  ///   when the primary one fails. Passing either replaces the whole list.
  /// - [port], [timeout] (seconds) and [samples]: forwarded to the client.
  /// - [apiUrl] / [parseResponse]: the HTTP time endpoint used on the web,
  ///   where UDP is not available (see [NtpBase.apiUrl]).
  /// - [syncInterval] and [retryCooldown]: see the properties with those names.
  static void configure({
    NtpServer? server,
    String? customServer,
    List<NtpServer>? fallbackServers,
    List<String>? customFallbackServers,
    int? port,
    int? timeout,
    int? samples,
    String? apiUrl,
    NtpResponseParser? parseResponse,
    Duration? syncInterval,
    Duration? retryCooldown,
  }) {
    if (port != null) RangeError.checkValueInInterval(port, 1, 65535, 'port');
    if (timeout != null && timeout < 1) {
      throw RangeError.range(timeout, 1, null, 'timeout');
    }
    if (samples != null && samples < 1) {
      throw RangeError.range(samples, 1, null, 'samples');
    }
    if (parseResponse != null && (apiUrl ?? _apiUrl) == null) {
      throw ArgumentError.value(
        parseResponse,
        'parseResponse',
        'requires apiUrl',
      );
    }
    if (syncInterval != null) AccurateTime.syncInterval = syncInterval;
    if (retryCooldown != null) AccurateTime.retryCooldown = retryCooldown;

    _primaryHost = customServer ?? server?.host ?? _primaryHost;
    if (fallbackServers != null || customFallbackServers != null) {
      _fallbackHosts = [
        ...?fallbackServers?.map((server) => server.host),
        ...?customFallbackServers,
      ];
    }
    _port = port ?? _port;
    _timeout = timeout ?? _timeout;
    _samples = samples ?? _samples;
    _apiUrl = apiUrl ?? _apiUrl;
    _parseResponse = parseResponse ?? _parseResponse;
  }

  /// Maximum age of a synchronization before a new one is required.
  ///
  /// Defaults to 60 minutes.
  static Duration get syncInterval => _syncInterval;

  static set syncInterval(Duration value) {
    _syncInterval = _checkNotNegative(value, 'syncInterval');
  }

  /// Time to wait after a failed synchronization before trying again.
  ///
  /// Defaults to 15 seconds.
  static Duration get retryCooldown => _retryCooldown;

  static set retryCooldown(Duration value) {
    _retryCooldown = _checkNotNegative(value, 'retryCooldown');
  }

  /// Updates [syncInterval].
  static void setSyncInterval(Duration newInterval) {
    syncInterval = newInterval;
  }

  /// Updates [retryCooldown].
  static void setRetryCooldown(Duration duration) {
    retryCooldown = duration;
  }

  static Duration _checkNotNegative(Duration value, String name) {
    if (value.isNegative) {
      throw ArgumentError.value(value, name, 'must not be negative');
    }
    return value;
  }

  // --- State --------------------------------------------------------------

  /// The offset currently applied to the device clock (server time minus
  /// device time), or `null` if no offset was ever measured or restored.
  static Duration? get cachedOffset => _cachedOffset;

  /// Returns the full [NtpResponse] telemetry from the last successful sync.
  static NtpResponse? get lastSyncDetails => _lastSyncDetails;

  /// Returns the local time when the last successful synchronization occurred.
  static DateTime? get lastSyncTime => _lastSyncTime;

  /// Returns [lastSyncTime], or the current device time if there is none.
  @Deprecated(
    'Misnamed: it never returns null. Use lastSyncTime and handle null.',
  )
  static DateTime get lastSyncTimeOrNull => _lastSyncTime ?? _wallClock();

  /// Returns the local time when a synchronization attempt last failed.
  static DateTime? get lastFailedAttempt => _lastFailedAttempt;

  /// Whether the time returned right now is backed by a network
  /// synchronization that is still within [syncInterval] and consistent with
  /// the device clocks.
  ///
  /// It is `false` before the first successful synchronization (including
  /// after [restoreCache]), once the synchronization is too old, and when the
  /// device clock ran ahead of the monotonic clock.
  static bool get isSynchronized => _reconcileClocks() == _CacheState.fresh;

  /// Whether the device clock was proven to have moved backwards since the
  /// last successful synchronization.
  ///
  /// The returned time is not affected: it is recomputed from the monotonic
  /// clock. The flag is cleared by the next successful synchronization.
  ///
  /// A clock moved *forward* cannot be proven without the network, because it
  /// looks like a device suspension: it turns [isSynchronized] to `false` and
  /// is reported by [onClockTampered] after the next synchronization.
  static bool get isTampered {
    _reconcileClocks();
    return _tampered;
  }

  /// Broadcast stream that emits each time a change of the device clock is
  /// confirmed, with the amount it moved (positive = forward, negative =
  /// backward).
  ///
  /// A backward change is reported by the first read that follows it. A
  /// forward change is reported by the next successful synchronization, once
  /// a device suspension has been ruled out. Each change is emitted once.
  static Stream<Duration> get onClockTampered => _tamperController.stream;

  // --- Reads --------------------------------------------------------------

  /// Returns the current accurate time.
  ///
  /// If [isUtc] is `true`, returns the time in UTC.
  /// If [isUtc] is `false` (default), returns the time in the local time zone.
  ///
  /// A network synchronization only happens when the cache is not usable
  /// (see [isSynchronized]) or [forceRefresh] is `true`; a call made while
  /// one is already in flight joins it. [server] (or the raw hostname
  /// [customServer]), [fallbackServers], [port], [timeout] and [samples]
  /// apply to that synchronization and default to the values set with
  /// [configure].
  ///
  /// When [samples] > 1, performs multi-sample clock filtering and selects the
  /// measurement with the lowest round-trip delay.
  ///
  /// If [allowFallback] is `true` (default) and the time cannot be
  /// synchronized, the device time plus the last known offset is returned.
  /// If it is `false`, an [NtpException] is thrown instead: the returned time
  /// is then always backed by a successful synchronization.
  static Future<DateTime> now({
    bool isUtc = false,
    NtpServer? server,
    String? customServer,
    List<NtpServer>? fallbackServers,
    int? port,
    int? timeout,
    int? samples,
    bool forceRefresh = false,
    bool allowFallback = true,
  }) async {
    Duration? measuredOffset;

    if (forceRefresh || _reconcileClocks() != _CacheState.fresh) {
      final mayRetry = forceRefresh || _ongoingSync != null || !_isInCooldown();
      if (mayRetry) {
        try {
          final response = await _sync(
            _resolveRequest(
              server: server,
              customServer: customServer,
              fallbackServers: fallbackServers,
              port: port,
              timeout: timeout,
              samples: samples,
            ),
          );
          measuredOffset = response.offset;
        } on Exception {
          if (!allowFallback) rethrow;
        }
      } else if (!allowFallback) {
        throw NtpException(
          'Time is not synchronized and the last attempt failed less than '
          '${_retryCooldown.inSeconds}s ago (retry cooldown)',
          cause: _lastSyncError,
        );
      }
    }

    return _corrected(measuredOffset ?? _cachedOffset, isUtc: isUtc);
  }

  /// Queries accurate time and returns a full [NtpResponse] with telemetry
  /// (offset, round-trip delay, stratum, referenceId, etc.).
  ///
  /// Uses the cached telemetry if the cache is usable and [forceRefresh] is
  /// `false`, updating [NtpResponse.dateTime] to the current instant.
  /// Otherwise it synchronizes, and throws if that fails.
  static Future<NtpResponse> query({
    bool isUtc = false,
    NtpServer? server,
    String? customServer,
    List<NtpServer>? fallbackServers,
    int? port,
    int? timeout,
    int? samples,
    bool forceRefresh = false,
  }) async {
    final isFresh = _reconcileClocks() == _CacheState.fresh;
    final cached = _lastSyncDetails;

    final NtpResponse details;
    if (forceRefresh || !isFresh || cached == null) {
      details = await _sync(
        _resolveRequest(
          server: server,
          customServer: customServer,
          fallbackServers: fallbackServers,
          port: port,
          timeout: timeout,
          samples: samples,
        ),
      );
    } else {
      details = cached.copyWith(offset: _cachedOffset);
    }

    return details.copyWith(
      dateTime: _corrected(details.offset, isUtc: isUtc),
    );
  }

  /// Returns the current accurate time synchronously using the cached offset.
  ///
  /// If [isUtc] is `true`, returns the time in UTC.
  /// If [isUtc] is `false` (default), returns the time in the local time zone.
  ///
  /// It never waits for the network. If no offset is cached yet it returns
  /// the device time; if the cache is not usable (see [isSynchronized]) it
  /// starts a background synchronization, unless one is already running or
  /// the last one failed less than [retryCooldown] ago.
  static DateTime nowSync({
    bool isUtc = false,
    NtpServer? server,
    String? customServer,
    List<NtpServer>? fallbackServers,
    int? port,
    int? timeout,
    int? samples,
  }) {
    final isFresh = _reconcileClocks() == _CacheState.fresh;
    if (!isFresh && _ongoingSync == null && !_isInCooldown()) {
      // Errors are reported through lastFailedAttempt, never thrown here.
      _sync(
        _resolveRequest(
          server: server,
          customServer: customServer,
          fallbackServers: fallbackServers,
          port: port,
          timeout: timeout,
          samples: samples,
        ),
      ).ignore();
    }

    return _corrected(_cachedOffset, isUtc: isUtc);
  }

  /// Emits a continuous stream of accurate [DateTime] values at [interval].
  ///
  /// Ideal for live clocks, auction timers, and TOTP countdowns. The first
  /// value comes from [now], the following ones from [nowSync], which
  /// resynchronizes in the background whenever the cache stops being usable.
  static Stream<DateTime> stream({
    Duration interval = const Duration(seconds: 1),
    bool isUtc = false,
    NtpServer? server,
    String? customServer,
    List<NtpServer>? fallbackServers,
    int? port,
    int? timeout,
    int? samples,
  }) async* {
    yield await now(
      isUtc: isUtc,
      server: server,
      customServer: customServer,
      fallbackServers: fallbackServers,
      port: port,
      timeout: timeout,
      samples: samples,
    );

    yield* Stream<DateTime>.periodic(
      interval,
      (_) => nowSync(
        isUtc: isUtc,
        server: server,
        customServer: customServer,
        fallbackServers: fallbackServers,
        port: port,
        timeout: timeout,
        samples: samples,
      ),
    );
  }

  /// Returns the current accurate time as an ISO 8601 string.
  ///
  /// [isUtc] defaults to `true` (UTC). The other arguments behave as in [now].
  static Future<String> nowToIsoString({
    bool isUtc = true,
    NtpServer? server,
    String? customServer,
    List<NtpServer>? fallbackServers,
    int? port,
    int? timeout,
    int? samples,
    bool forceRefresh = false,
    bool allowFallback = true,
  }) async {
    final time = await now(
      isUtc: isUtc,
      server: server,
      customServer: customServer,
      fallbackServers: fallbackServers,
      port: port,
      timeout: timeout,
      samples: samples,
      forceRefresh: forceRefresh,
      allowFallback: allowFallback,
    );
    return time.toIso8601String();
  }

  // --- Cache management ---------------------------------------------------

  /// Restores a previously saved [offset] (e.g. from `SharedPreferences` or
  /// secure storage) so that [nowSync] is accurate right at startup.
  ///
  /// The restored offset is provisional: the device clock may have been
  /// changed while the app was closed, so [isSynchronized] stays `false` and
  /// the first [now] (or a background sync started by [nowSync]) still
  /// contacts the network. If that fails, the restored offset keeps being
  /// used.
  ///
  /// [syncTime] is the moment the offset was originally measured; it is only
  /// reported back through [lastSyncTime].
  static void restoreCache({
    required Duration offset,
    DateTime? syncTime,
  }) {
    _cachedOffset = offset;
    _anchor = null;
    _tampered = false;
    _lastSyncTime = syncTime;
    _lastSyncDetails = NtpResponse(
      dateTime: _wallClock().add(offset),
      offset: offset,
      roundTripDelay: Duration.zero,
      server: 'cache',
      referenceId: 'CACH',
    );
  }

  /// Clears the cached offset, telemetry and failure state, and discards the
  /// result of any synchronization still in flight.
  ///
  /// The settings applied with [configure] are kept.
  static void clearCache() {
    _generation++;
    _cachedOffset = null;
    _lastSyncDetails = null;
    _lastSyncTime = null;
    _anchor = null;
    _tampered = false;
    _lastFailedAttempt = null;
    _lastFailedMonotonic = null;
    _lastSyncError = null;
    _ongoingSync = null;
  }

  /// Replaces the clocks read by this class. Passing `null` restores the
  /// real one.
  @visibleForTesting
  static void debugSetClocks({
    DateTime Function()? wallClock,
    Duration Function()? monotonicClock,
  }) {
    _wallClock = wallClock ?? DateTime.now;
    _monotonicClock = monotonicClock ?? _stopwatchElapsed;
  }

  /// Restores the initial state: cache, configuration, clocks and client
  /// factory.
  @visibleForTesting
  static void debugReset() {
    clearCache();
    debugSetClocks();
    ntpClientFactory = null;
    _primaryHost = NtpServer.google.host;
    _fallbackHosts = const [];
    _port = _defaultPort;
    _timeout = _defaultTimeout;
    _samples = 1;
    _apiUrl = null;
    _parseResponse = null;
    _syncInterval = _defaultSyncInterval;
    _retryCooldown = _defaultRetryCooldown;
  }

  // --- Internals ----------------------------------------------------------

  /// Device time plus [offset], in the requested time zone.
  static DateTime _corrected(Duration? offset, {required bool isUtc}) {
    final deviceTime = _wallClock();
    final corrected = offset == null ? deviceTime : deviceTime.add(offset);
    return isUtc ? corrected.toUtc() : corrected.toLocal();
  }

  /// Compares the wall clock with the monotonic clock since the anchor and
  /// returns how far the cache can be trusted.
  ///
  /// A wall clock found *behind* the monotonic clock is a proven clock change
  /// (a monotonic clock never runs ahead of real time): the offset is
  /// corrected in place from the monotonic clock and the change is reported.
  static _CacheState _reconcileClocks() {
    final anchor = _anchor;
    final offset = _cachedOffset;
    if (anchor == null || offset == null) return _CacheState.missing;

    final wallNow = _wallClock();
    final monotonicNow = _monotonicClock();
    final wallElapsed = wallNow.difference(anchor.wall);
    final monotonicElapsed = monotonicNow - anchor.monotonic;
    final skew = wallElapsed - monotonicElapsed;

    final tolerance = _toleratedSkew(monotonicElapsed);
    if (skew > tolerance) return _CacheState.suspect;

    var syncAge = anchor.syncAge + monotonicElapsed;
    if (skew < -tolerance) {
      _cachedOffset = offset - skew;
      _anchor = _Anchor(
        wall: wallNow,
        monotonic: monotonicNow,
        syncAge: syncAge,
      );
      _tampered = true;
      _tamperController.add(skew);
    } else if (skew > Duration.zero) {
      // Within tolerance the wall clock may still be the one that kept
      // counting (short suspension): age the cache by the larger of the two.
      syncAge = anchor.syncAge + wallElapsed;
    }

    return syncAge > _syncInterval ? _CacheState.expired : _CacheState.fresh;
  }

  /// The divergence tolerated between the two clocks after [elapsed]: a fixed
  /// margin plus the drift they may have accumulated in the meantime.
  static Duration _toleratedSkew(Duration elapsed) =>
      _maxClockSkew + elapsed ~/ _driftDivisor;

  /// Whether the last synchronization failed less than [retryCooldown] ago.
  static bool _isInCooldown() {
    final failedAt = _lastFailedMonotonic;
    return failedAt != null && _monotonicClock() - failedAt < _retryCooldown;
  }

  /// Merges per-call arguments with the configured defaults.
  static _SyncRequest _resolveRequest({
    NtpServer? server,
    String? customServer,
    List<NtpServer>? fallbackServers,
    int? port,
    int? timeout,
    int? samples,
  }) {
    final fallbacks =
        fallbackServers?.map((server) => server.host) ?? _fallbackHosts;
    return (
      // A set literal keeps insertion order and drops duplicated hosts.
      servers: <String>{
        customServer ?? server?.host ?? _primaryHost,
        ...fallbacks,
      }.toList(growable: false),
      port: port ?? _port,
      timeout: timeout ?? _timeout,
      samples: samples ?? _samples,
    );
  }

  static NtpBase _createClient(String host, _SyncRequest request) {
    final factory = ntpClientFactory;
    if (factory != null) {
      return factory(
        server: host,
        port: request.port,
        timeout: request.timeout,
        isUtc: true,
      );
    }
    return NtpClient(
      server: host,
      port: request.port,
      timeout: request.timeout,
      apiUrl: _apiUrl,
      parseResponse: _parseResponse,
      isUtc: true,
    );
  }

  /// Starts a synchronization, or joins the one already in flight.
  static Future<NtpResponse> _sync(_SyncRequest request) {
    final ongoing = _ongoingSync;
    if (ongoing != null) return ongoing;

    late final Future<NtpResponse> future;
    future = _performSync(request).whenComplete(() {
      // clearCache() may have let a newer sync start in the meantime.
      if (identical(_ongoingSync, future)) _ongoingSync = null;
    });
    return _ongoingSync = future;
  }

  /// Queries the servers of [request] in order until one answers.
  static Future<NtpResponse> _performSync(_SyncRequest request) async {
    final generation = _generation;
    final triedEndpoints = <String>{};
    Object? lastError;
    StackTrace? lastStackTrace;

    for (final host in request.servers) {
      final client = _createClient(host, request);
      // On the web every host maps to the same HTTP endpoint: query it once.
      if (!triedEndpoints.add(client.endpoint)) continue;

      final NtpResponse response;
      try {
        response = await client.query(samples: request.samples);
      } on Exception catch (e, stackTrace) {
        lastError = e;
        lastStackTrace = stackTrace;
        continue;
      }

      if (generation == _generation) _storeSync(response);
      return response;
    }

    if (generation == _generation) {
      _lastFailedAttempt = _wallClock();
      _lastFailedMonotonic = _monotonicClock();
      _lastSyncError = lastError;
    }
    Error.throwWithStackTrace(
      lastError ?? const NtpException('Failed to synchronize NTP time'),
      lastStackTrace ?? StackTrace.current,
    );
  }

  /// Makes [response] the new cache and settles any pending clock doubt.
  static void _storeSync(NtpResponse response) {
    final wallNow = _wallClock();
    final monotonicNow = _monotonicClock();

    final anchor = _anchor;
    final previousOffset = _cachedOffset;
    if (anchor != null && previousOffset != null) {
      final monotonicElapsed = monotonicNow - anchor.monotonic;
      final skew = wallNow.difference(anchor.wall) - monotonicElapsed;
      // The device clocks disagreed: if the offset moved as well, the wall
      // clock was changed; if it did not, the device was only suspended.
      final clockChange = previousOffset - response.offset;
      if (skew.abs() > _toleratedSkew(monotonicElapsed) &&
          clockChange.abs() > _maxClockSkew) {
        _tamperController.add(clockChange);
      }
    }

    _cachedOffset = response.offset;
    _lastSyncDetails = response;
    _lastSyncTime = wallNow;
    _anchor = _Anchor(wall: wallNow, monotonic: monotonicNow);
    _tampered = false;
    _lastFailedAttempt = null;
    _lastFailedMonotonic = null;
    _lastSyncError = null;
  }
}
