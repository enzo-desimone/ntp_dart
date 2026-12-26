# Changelog

## 1.6.1

No changes to the code of the package.

- **New documentation**: a shorter README, and separate guides for [AccurateTime](doc/accurate-time.md), [the changes of the clock](doc/clock-changes.md), [the servers and the web](doc/servers.md) and [the migration](doc/migration.md) from every 1.x version and from the `ntp` package.
- **New example**: a race among seven time servers, that tells you if your device is late. It runs on all six platforms. The old one is still there, as [`example/bin/console.dart`](example/bin/console.dart).

## 1.6.0

A reliability release: it fixes the bugs found in a full audit of the package, reworks clock change detection, and reorganizes the code. No code change is required to upgrade, but a few behaviours are different: see **Behaviour changes** below.

### Fixes

- **Web: the default endpoint did not work in browsers.** `postman-echo.com/time/now` sends no CORS headers, so every request was blocked, `NtpClient().now()` threw, and `AccurateTime.now()` silently returned the device time. The default is now the Cloudflare trace endpoint (`https://www.cloudflare.com/cdn-cgi/trace`), which allows cross-origin requests.
- **Web: failover queried the same URL several times.** `server` and `fallbackServers` are ignored on the web, so every "fallback" repeated the same HTTP request. Sources are now deduplicated by the endpoint they really query (new `NtpBase.endpoint`).
- **Web: half a second of systematic lag.** HTTP time sources report whole seconds; the client now assumes the middle of that second (+500 ms), which keeps the error within ± 0.5 s. Sub-second sources and custom `parseResponse` results are used unchanged.
- **Web: the built-in parser accepted garbage.** A bare Unix timestamp such as `1760428800` was read as the year 176049. Unix timestamps (seconds or milliseconds) are now supported, ISO-8601 is validated strictly, and an ISO-8601 time without zone is read as UTC instead of device-local time.
- **`restoreCache()` defeated tamper protection.** A restored offset was treated as freshly synchronized for the whole `syncInterval`, so a clock changed while the app was closed went unnoticed for up to an hour. It is now provisional: `nowSync()` uses it at once, but the first `now()` still verifies it on the network. Passing the real `syncTime` no longer raises a false tamper alarm.
- **False tamper alarms after device sleep.** On Android and Linux the monotonic clock stops while the device is suspended, which looked exactly like a clock moved forward. A divergence in that direction is now confirmed by the next synchronization before anything is reported (see **Clock change detection**).
- **`onClockTampered` fired on every read.** A single clock jump produced one event per call to `now()`/`nowSync()` (one per tick with `stream()`). Each change is now emitted exactly once.
- **`AccurateTime.query()` crashed** with `Null check operator used on a null value` when `clearCache()` was called during the synchronization. `now()` and `query()` now use the measurement they awaited even if the cache was cleared meanwhile.
- **`allowFallback: false` was ignored during the retry cooldown**: `now()` returned the device time instead of throwing. It now throws an `NtpException` whose `cause` is the last synchronization error.
- **Request deduplication broke after `clearCache()`**: a discarded synchronization cleared the in-flight marker of the one started after it, allowing duplicate concurrent requests.
- **A multi-sample burst multiplied timeouts and ignored Kiss-o'-Death.** With `samples: N` an unreachable server cost N timeouts, and the client kept sending after a `DENY`/`RATE` reply, against RFC 5905. The burst now ends at the first failed sample: the error is rethrown if it was the first one, otherwise the best sample collected so far is returned.
- **`cachedOffset` became `Duration.zero` after a failed first sync**, making "never synchronized" indistinguishable from "no offset". It now stays `null`.
- **`NtpBase.query()` ignored `samples`** although it was documented.
- **`writeNtpTimestamp` was one second off** for instants before 1970.
- **`pubspec.yaml` declared Dart `>=3.1.2`** while the `http ^1.6.0` dependency already required 3.4. The constraint is now `^3.4.0`.

### Clock change detection

- The cache is anchored to a monotonic clock at every synchronization and both clocks are compared on every read.
- **Backward changes are proven and corrected locally.** A monotonic clock never runs ahead of real time, so a device clock found behind it was certainly changed: the time stays correct without any network access, `isTampered` becomes `true` until the next sync, and `onClockTampered` emits on the first read.
- **Forward changes are confirmed by the next synchronization.** They are indistinguishable from a device suspension until the server is asked again; `onClockTampered` then emits only if the offset really moved. While offline such a change stays undetected: use `now(allowFallback: false)` or `isSynchronized` when that matters.
- `onClockTampered` now carries the amount the clock moved (positive = forward, negative = backward).
- The 2-second tolerance now grows by 0.05% of the time elapsed since the last sync, so the natural drift between the two clocks over a long `syncInterval` is not mistaken for a change.
- **New `AccurateTime.isSynchronized`**: `true` when the returned time is backed by a network sync that is fresh and consistent with the device clocks.

### Features

- **`AccurateTime.configure()`** sets the servers, port, timeout, samples, sync interval, retry cooldown, and the web `apiUrl`/`parseResponse` once for every call. Per-call arguments still override it. `customFallbackServers` accepts raw hostnames, which `fallbackServers` could not.
- **Typed exceptions**: `NtpException` (with `message` and `cause`), `NtpTimeoutException` (also a `TimeoutException`, on every platform including DNS timeouts), and `NtpKissOfDeathException` (with the kiss `code`). They all implement `Exception`, so existing handlers keep working.
- **Stronger anti-spoofing on UDP**: the request carries a random 64-bit nonce instead of the local time plus 8 random bits (which also stops leaking the device clock), replies are accepted only from the address and port that were queried, and only server-mode packets are accepted.
- **IPv6 fallback**: when the IPv4 address of a host cannot be used from the current network, the client tries its IPv6 address. Timeouts are never multiplied.
- **`NtpResponse.copyWith()`**, value equality, and `hashCode`.
- **`NtpServer.host`**, `AccurateTime.syncInterval` and `AccurateTime.retryCooldown` setters (negative durations are rejected), `samples` on `nowSync()`, and `samples`/`fallbackServers` on `stream()`.
- **`apiUrl` can be used without `parseResponse`**: the response is then read by the built-in parser.

### Behaviour changes

- `AccurateTime.cachedOffset` is `null`, not `Duration.zero`, until an offset is measured or restored.
- `restoreCache()` leaves `isSynchronized` at `false` and `lastSyncTime` at the given `syncTime` (or `null`).
- `isTampered` reports proven backward changes only; a forward divergence turns `isSynchronized` to `false` instead.
- `now()` returns a fresh cache immediately instead of waiting for a synchronization started by another call.
- `NtpResponse.stratum` defaults to `0` (unspecified) and is `0` on the web and for a restored cache; it was a made-up `1`.
- On the web the default source is Cloudflare trace.
- Dart 3.4 is the minimum SDK.

### Deprecated

- `NtpServer.url`: it is a hostname, use `NtpServer.host`.
- `AccurateTime.lastSyncTimeOrNull`: it never returned `null`, use `lastSyncTime`.
- The `package:ntp_dart/models/...` libraries: import `package:ntp_dart/ntp_dart.dart`. The old paths still work and will be removed in 2.0.0.
- `AccurateTime.ntpClientFactory` and the static packet/parsing helpers of `NtpClient` are now marked `@visibleForTesting`. `NtpClient.buildNtpPacket()` ignores its argument, since the request no longer carries the local time.

### Internal

- Sources moved to `lib/src/`. The protocol logic is now made of pure functions (`ntp_packet.dart`, `http_time_parser.dart`) tested without sockets, and the best-of-N sampling loop is shared by the UDP client, the HTTP client, and `NtpBase`.
- The test suite was split by area and grew from 45 to 127 tests. `AccurateTime` is tested against simulated clocks, so clock changes, suspensions, and expirations are deterministic.
- The example was rewritten, and the README was reorganized with a table of contents, a quick start, a migration guide, a platform matrix, and an FAQ.

## 1.5.2
- Improved package description, `pub.dev` topics (`datetime`), comparison documentation, and dev dependencies.

## 1.5.1
- Fixed License badge markdown link syntax in `README.md`.

## 1.5.0
- **Full NTP Telemetry (`NtpResponse`)**: Call `NtpClient().query()` or `AccurateTime.query()` to inspect `offset`, `roundTripDelay`, `stratum`, `leapIndicator`, `referenceId`, `rootDelay`, and `rootDispersion`.
- **Multi-Sample Filtering & Server Fallbacks**: Pass `samples: 3` to select the lowest-RTT packet and `fallbackServers: [...]` to automatically failover if the primary server is unreachable.
- **Live Clock Stream & Tamper Detection**: Listen to `AccurateTime.stream()` for periodic accurate ticks and `AccurateTime.onClockTampered` (or `AccurateTime.isTampered`) to detect manual system clock changes.
- **Offline Cache Restore**: Call `AccurateTime.restoreCache(offset: ...)` on startup to hydrate a saved offset before network sync.
- **Zero-Conflict Web Parser**: Removed `intl` dependency and added built-in support for RFC 1123, Cloudflare Trace (`ts=`), ISO-8601, and HTTP `Date` headers.

## 1.4.0

- **Web Local Time & Timeout Consistency**: Fixed `isUtc: false` returning UTC instead of local `DateTime` in `ntp_web.dart` and unified timeout errors to throw `TimeoutException` across all platforms.
- **High-Performance & Zero-Lag Architecture**:
  - **Zero Post-Completion Lag (`ntp_io.dart`)**: Computed final `DateTime` *after* asynchronous socket/stream cleanup (`await subscription.cancel()`, `socket.close()`), eliminating microtask and cleanup delay bias from the measured offset.
  - **Pure 64-bit Integer Timestamp Arithmetic**: Replaced floating-point timestamp conversions with exact rounded 64-bit integer math in `writeNtpTimestamp` and `parseNtpTimestamps`, avoiding intermediate `DateTime` heap allocations on the UDP receive hot path.
  - **Monotonic RTT & Pre-compiled Web Parsers**: Used monotonic `Stopwatch` for UDP and HTTP round-trip measurements, bypassed DNS lookup via `InternetAddress.tryParse` when `server` is already an IP literal, and pre-compiled `Uri` and `DateFormat` instances in `ntp_web.dart`.
- **Monotonic Clock & Anti-Tamper Protection (`AccurateTime`)**:
  - Paired wall-clock checks with a monotonic `Stopwatch` to detect forward or backward system clock tampering (`> 2s` divergence between wall-clock and monotonic elapsed time) and immediately force resynchronization.
- **Cache Poisoning & Offline Resilience**: Fixed issue where initial network failure would lock in a `Duration.zero` offset for `syncInterval` (60m). Introduced configurable `retryCooldown` (default 15s) and ensured `lastSyncTime` only updates on successful synchronizations.
- **RFC 5905 & RFC 4330 Protocol Compliance**:
  - Implemented Origin Timestamp validation against client request Transmit Timestamp to reject spoofed, delayed, or cross-talk packets.
  - Added Leap Indicator check (`LI == 3`) and Stratum validation (`Stratum > 15`), plus Kiss-o'-Death (KoD) detection (`Stratum == 0`) with zero-copy rejection code parsing (e.g. `RATE`, `DENY`).
  - Added Year 2036 NTP Era 1 rollover handling in timestamp parsing and SNTP compatibility when `Receive Timestamp (T2)` is omitted.
- **UDP Socket Buffer Draining & Concurrency**:
  - Drained all queued UDP datagrams per `RawSocketEvent.read` in a `while` loop so truncated or spoofed packets in the OS buffer do not stall valid responses behind them.
  - Resolved race condition where duplicate datagrams could throw `Bad state: Future already completed`.
  - Added generation counter in `AccurateTime.clearCache()` to discard in-flight network responses and prevent stale cache resurrection.
- **Strict Analyzer & Expanded Test Suite**: Enabled `strict-casts`, `strict-inference`, and `strict-raw-types` in `analysis_options.yaml`, exported `NtpBase`, and expanded the test suite to 37 unit tests.

## 1.3.2
- **Documentation & Showcase**: Added package screenshot metadata in `pubspec.yaml` for pub.dev preview.

## 1.3.1
- **Unhandled Exception Fix**: Fixed uncaught asynchronous exceptions (`TimeoutException`, `SocketException`, and DNS lookup errors) leaking to `PlatformDispatcher.onError` during background synchronization triggered by `AccurateTime.nowSync()`.
- **In-Flight Request Deduplication**: Added synchronization deduplication to prevent duplicate network requests and socket allocations when `AccurateTime.nowSync()` or `AccurateTime.now()` are called concurrently.
- **Cache Management**: Enhanced `AccurateTime.clearCache()` to properly reset in-flight synchronization state.

## 1.3.0
- **Refactored Cache**: Transitioned `AccurateTime` cache to use time offset calculation (`cachedOffset`) rather than absolute datetime tracking, boosting reliability and simplifying local drift corrections.
- **Microsecond Precision**: Enhanced UDP packet timestamp parsing and math to support full microsecond accuracy (matching Dart's `DateTime` resolution).
- **Socket and Stream Safety**: Rewrote UDP networking in `ntp_io.dart` with robust `try-finally` blocks to guarantee socket closure and prevent resource leakages on bad networks or cancellation.
- **RFC 5905 Security Compliance**: Implemented transmit timestamp writing and randomized low-order bits on client request packets to resist off-path spoofing and replay attacks.
- **NtpServer Enum**: Introduced `NtpServer` enum offering curated, ultra-reliable servers (`google`, `cloudflare`, `apple`, `microsoft`, `nist`, `pool`).
- **Flexible Fallbacks**: Added `allowFallback` and `forceRefresh` to `AccurateTime.now()`.
- **Test Suite**: Introduced a comprehensive unit testing framework in `test/ntp_dart_test.dart`.

## 1.2.1
- Added `isUtc` parameter (default `false`) to `AccurateTime.now()`, `AccurateTime.nowSync()`, and `AccurateTime.nowToIsoString()`.
- Fixed caching logic in `AccurateTime` to always store UTC and convert to local only when requested.

## 1.2.0
- Added `apiUrl` and `parseResponse` parameters to `NtpBase` to allow custom API endpoints and response parsing on Web.
- Added `isUtc` parameter (default `false`) to control whether to return UTC or Local time.
- Implemented latency compensation for both Web and IO.
- Improved NTP timestamp parsing in IO to support millisecond precision.
- Added timeout support for Web NTP requests.
- Updated dependencies: `http` to ^1.6.0 and `intl` to ^0.20.2.

## 1.1.1
- Added `AccurateTime.nowSync()` method to provide a synchronous time value, useful for UI rendering while the first sync is in progress.
- Change logic for conditional import based on platform. No breaking API changes.
- Updated `http` dependency (previously 1.4.0) to 1.5.0.
- Refreshed README and examples to reflect the new platform setup and usage notes.

## 1.0.2
- Update documentation

## 1.0.1
- Enable flutter web wasm compatibility

## 1.0.0
- Publish package
