# 🌐 NTP Dart

<p align="center">
  <img src="https://raw.githubusercontent.com/enzo-desimone/ntp_dart/master/example/ntp-dart.webp" alt="NTP Dart Preview" width="420" style="border-radius: 16px; box-shadow: 0 8px 24px rgba(0,0,0,0.12);" />
</p>

<p align="center">
  <a href="https://pub.dev/packages/ntp_dart"><img src="https://img.shields.io/pub/v/ntp_dart?style=for-the-badge&logo=dart&color=0052CC" alt="Pub Version" /></a>
  <a href="https://pub.dev/packages/ntp_dart/score"><img src="https://img.shields.io/pub/points/ntp_dart?style=for-the-badge&color=0052CC" alt="Pub Points" /></a>
  <a href="https://pub.dev/packages/ntp_dart"><img src="https://img.shields.io/badge/Platforms-Android%20%7C%20iOS%20%7C%20Web%20%7C%20macOS%20%7C%20Windows%20%7C%20Linux-0052CC?style=for-the-badge" alt="Platform Support" /></a>
  <a href="https://opensource.org/licenses/MIT"><img src="https://img.shields.io/badge/License-MIT-333333?style=for-the-badge" alt="License" /></a>
</p>

---

**NTP Dart** is the complete **NTP / SNTP time synchronization client for Flutter and Dart** on **Android, iOS, Web (WASM), macOS, Windows, and Linux**. Get an **accurate UTC and local time that does not depend on the device clock**, over **UDP** on native platforms and **HTTP** on the web, with **offset caching**, **multi-server failover**, **lowest-RTT multi-sample filtering**, **full RFC 5905 telemetry**, a **live clock stream**, and **clock change (tamper) detection**. Pure Dart, zero `intl` dependency.

---

## 📑 Table of Contents

- [✨ Features](#-features)
- [📦 Installation](#-installation)
- [🚀 Quick Start](#-quick-start)
- [🎯 Direct NTP Query](#-direct-ntp-query)
- [⚡ Cached Time with `AccurateTime`](#-cached-time-with-accuratetime)
  - [1. Configure Once](#1-configure-once)
  - [2. Async and Sync Reads](#2-async-and-sync-reads)
  - [3. Failover Servers](#3-failover-servers)
  - [4. Fallback vs Strict Mode](#4-fallback-vs-strict-mode)
- [📊 Full NTP Telemetry](#-full-ntp-telemetry)
- [⏰ Live Clock Stream](#-live-clock-stream)
- [🚨 Clock Change Detection](#-clock-change-detection)
- [🔋 Offline Startup](#-offline-startup)
- [🌐 Web & WASM](#-web--wasm)
- [🧯 Error Handling](#-error-handling)
- [🔄 Migration Guide (v1.5.x ➔ v1.6.x)](#-migration-guide-v15x--v16x)
- [📄 API Reference](#-api-reference)
- [🆚 Platform & Feature Matrix](#-platform--feature-matrix)
- [🏆 Comparison with Legacy `ntp` Packages](#-comparison-with-legacy-ntp-packages)
- [❓ Frequently Asked Questions (FAQ)](#-frequently-asked-questions-faq)
- [🤝 Contributing & License](#-contributing--license)

---

## ✨ Features

- **⚡ One-Line Accurate Time**: `await AccurateTime.now()` synchronizes with an NTP server once, then answers from a cached offset. `AccurateTime.nowSync()` never waits for the network.
- **🛠 Cross-Platform, Zero Conflicts**: Native UDP NTP/SNTP on **Mobile, Desktop, and Server**, HTTP on **Web & WASM**. Pure Dart with **no `intl` dependency**, so it never conflicts with `flutter_localizations`.
- **🎯 Precise Measurements**: Microsecond integer math, monotonic round-trip latency compensation, and **multi-sample burst filtering** (`samples: N`) that keeps the lowest-delay measurement.
- **📊 Full RFC 5905 Telemetry**: Inspect `offset`, `roundTripDelay`, `stratum`, `leapIndicator`, `referenceId`, `rootDelay`, and `rootDispersion` through `NtpResponse`.
- **🚨 Clock Change Detection**: Every read is cross-checked against a monotonic clock. Backward changes are corrected on the spot, forward changes are confirmed by the next sync (`onClockTampered`, `isTampered`, `isSynchronized`).
- **🔐 Hardened Protocol**: Random 64-bit request nonce, reply source check, Kiss-o'-Death handling, stratum and leap validation, and Year 2036 (NTP Era 1) rollover support.
- **🔋 Offline-First & Resilient**: Automatic multi-server failover (`fallbackServers`), retry cooldown, and cold-start offset restore (`restoreCache`).
- **⏰ Live Clock Stream**: `AccurateTime.stream()` drives clocks, auction countdowns, and TOTP timers.
- **🧯 Typed Errors**: `NtpException`, `NtpTimeoutException`, and `NtpKissOfDeathException` instead of generic exceptions.

---

## 📦 Installation

Add `ntp_dart` to your Flutter or Dart project:

```bash
flutter pub add ntp_dart
```

Or add it directly to your `pubspec.yaml`:

```yaml
dependencies:
  ntp_dart: ^1.6.0
```

Requires Dart 3.4 or later.

---

## 🚀 Quick Start

### Step 1: Get the Accurate Time

The first call contacts an NTP server (Google Public NTP by default) and caches the offset between the server and the device clock:

```dart
import 'package:ntp_dart/ntp_dart.dart';

Future<void> main() async {
  final DateTime now = await AccurateTime.now();               // Local time zone
  final DateTime utc = await AccurateTime.now(isUtc: true);    // UTC

  print('Accurate time: $now');
}
```

### Step 2: Read It Anywhere, Instantly

Later reads come from the cache. Inside widgets and `build` methods use the synchronous getter, which never waits for the network:

```dart
final DateTime now = AccurateTime.nowSync();
```

The cache is refreshed automatically every 60 minutes, and sooner if the device clock stops being consistent.

---

## 🎯 Direct NTP Query

Use `NtpClient` for a one-off measurement without any cache:

```dart
// Standard NTP fetch (pool.ntp.org)
final DateTime now = await NtpClient().now();

// Custom server, UTC result, 3-sample burst with full telemetry
final NtpResponse response = await NtpClient(
  server: NtpServer.cloudflare.host,
  timeout: 3,        // Seconds, per request
  isUtc: true,
).query(samples: 3);

print('Offset: ${response.offset.inMilliseconds} ms');
```

> [!TIP]
> **Multi-sample bursts (`samples: N`)**: the client takes up to N measurements and keeps the one with the lowest round-trip delay, which is the most accurate. The burst ends at the first failed measurement, so an unreachable server costs a single timeout.

---

## ⚡ Cached Time with `AccurateTime`

`AccurateTime` keeps a synchronized clock without spamming the network. It measures the offset between the server and the device clock once, then answers from that cache until `syncInterval` has passed.

### 1. Configure Once

Optional. Call it at startup to set the defaults of every later call:

```dart
AccurateTime.configure(
  server: NtpServer.cloudflare,                          // Primary server
  fallbackServers: [NtpServer.google, NtpServer.apple],  // Tried in order on failure
  customFallbackServers: ['ntp.example.org'],            // Raw hostnames
  samples: 3,                                            // Lowest-RTT filtering
  timeout: 4,                                            // Seconds, per request
  syncInterval: const Duration(minutes: 15),             // Default: 60 minutes
  retryCooldown: const Duration(seconds: 30),            // Default: 15 seconds
  apiUrl: 'https://api.example.com/time',                // Web only
);
```

### 2. Async and Sync Reads

```dart
// Async: checks the cache, synchronizes if needed
final DateTime now = await AccurateTime.now();

// Sync: returns at once, synchronizes in the background if needed
final DateTime instant = AccurateTime.nowSync();

// ISO 8601 string (UTC by default)
final String iso = await AccurateTime.nowToIsoString();

// Force a new measurement, ignoring a fresh cache
final DateTime fresh = await AccurateTime.now(forceRefresh: true);
```

### 3. Failover Servers

Arguments passed to a call override the configuration for that call:

```dart
final DateTime now = await AccurateTime.now(
  server: NtpServer.cloudflare,
  fallbackServers: [NtpServer.google, NtpServer.apple],
  samples: 3,
);
```

> [!NOTE]
> **The cache is shared.** The server arguments only choose the source contacted when a synchronization is needed: a fresh cache is returned whatever server is named. Use `forceRefresh: true` to measure against a specific server.

### 4. Fallback vs Strict Mode

```dart
// Default: if no server answers, returns the device time plus the last known offset
final DateTime bestEffort = await AccurateTime.now();

// Strict: returns only a time backed by a successful synchronization, throws otherwise
final DateTime trusted = await AccurateTime.now(allowFallback: false);

// Or check it yourself before trusting a value
if (AccurateTime.isSynchronized) {
  // Fresh sync, consistent with the device clocks
}
```

After a failed synchronization, new attempts wait for `retryCooldown` (15 seconds by default), so an offline app does not hammer the network.

---

## 📊 Full NTP Telemetry

Inspect detailed network and clock diagnostics via `AccurateTime.query()` or `NtpClient().query()`:

```dart
final NtpResponse telemetry = await AccurateTime.query(samples: 3);

print('Accurate Time: ${telemetry.dateTime}');
print('Clock Offset:  ${telemetry.offset.inMilliseconds} ms');
print('Net RTT Delay: ${telemetry.roundTripDelay.inMilliseconds} ms');
print('Server:        ${telemetry.server}');
print('Stratum:       ${telemetry.stratum} (Ref: ${telemetry.referenceId})');
```

### Properties of `NtpResponse`

| Property | Type | Description |
|---|---|---|
| `dateTime` | `DateTime` | Latency-compensated accurate time. |
| `offset` | `Duration` | Measured clock offset (`serverTime - localTime`). |
| `roundTripDelay` | `Duration` | Net round-trip network delay. |
| `server` | `String` | Hostname or API URL that answered. |
| `stratum` | `int` | Server stratum (`1` = primary reference, `2`–`15` = secondary, `0` = not an NTP source). |
| `leapIndicator` | `int` | Leap second warning (`0` none, `1` = +1 s, `2` = -1 s). |
| `referenceId` | `String?` | Reference ID (e.g. `'GOOG'`, `'GPS'`, or an IPv4 address). |
| `rootDelay` | `Duration` | Total round-trip delay to the primary reference source. |
| `rootDispersion` | `Duration` | Maximum error relative to the primary reference source. |

`NtpResponse` compares by value and has a `copyWith()`.

---

## ⏰ Live Clock Stream

Emit the accurate time at a fixed interval for clocks, countdowns, and TOTP timers:

```dart
final subscription = AccurateTime.stream(
  interval: const Duration(seconds: 1),
  isUtc: true,
).listen((utcNow) {
  print('Live UTC Tick: $utcNow');
});

// Later
await subscription.cancel();
```

The first value is synchronized over the network; the following ones come from the cache, which is refreshed in the background when needed.

---

## 🚨 Clock Change Detection

Find out when the user (or the system) changes the device clock:

```dart
// Emits once per confirmed change, with the amount the clock moved
AccurateTime.onClockTampered.listen((Duration change) {
  final direction = change.isNegative ? 'back' : 'forward';
  print('⚠️ Device clock moved $direction by ${change.abs()}');
});

// Or poll the current state
final bool tampered = AccurateTime.isTampered;        // Proven backward change
final bool trusted  = AccurateTime.isSynchronized;    // Time can be trusted now
```

Every read cross-checks the device clock against a monotonic clock:

| What happened | Returned time | `isSynchronized` | `isTampered` | `onClockTampered` |
|---|---|:---:|:---:|---|
| Clock moved **backwards** | Stays correct, recomputed without network | `true` | `true` until next sync | Emits on the first read |
| Clock moved **forwards** | Corrected by the next sync | `false` until next sync | `false` | Emits after the next successful sync |
| Device **suspended** (sleep) | Unaffected | `false` until next sync | `false` | Nothing |

> [!WARNING]
> **Forward changes need the network.** A clock moved forwards and a suspended device look identical from inside the app (on Android and Linux the monotonic clock stops during sleep), so only a new synchronization can tell them apart. While offline such a change goes undetected and `now()` keeps returning the device time plus the last offset. For rewards, licenses, and anything a user could cheat, use `now(allowFallback: false)` or check `isSynchronized`.

> [!NOTE]
> Differences below 2 seconds (plus 0.05% of the time elapsed since the last sync, to allow for clock drift) are tolerated and not reported.

---

## 🔋 Offline Startup

Restore a previously saved offset so `nowSync()` is accurate from the first frame, even before the first synchronization completes:

```dart
// After a successful sync, persist the offset (here with shared_preferences)
if (AccurateTime.isSynchronized) {
  await prefs.setInt('ntp_offset_us', AccurateTime.cachedOffset!.inMicroseconds);
}

// On app startup, before anything else
final savedOffsetUs = prefs.getInt('ntp_offset_us');
if (savedOffsetUs != null) {
  AccurateTime.restoreCache(offset: Duration(microseconds: savedOffsetUs));
}
```

> [!NOTE]
> **A restored offset is provisional.** The device clock may have been changed while the app was closed, so `isSynchronized` stays `false` and the first `now()` (or the background sync started by `nowSync()`) still contacts the network. If the device is offline, the restored offset keeps being used.

---

## 🌐 Web & WASM

Browsers cannot open UDP sockets, so on the web the time is read from an HTTP endpoint. By default that is the Cloudflare trace endpoint (`https://www.cloudflare.com/cdn-cgi/trace`); `server` and `port` are ignored.

```dart
import 'dart:convert';

// Another endpoint understood by the built-in parser
final time = await NtpClient(apiUrl: 'https://1.1.1.1/cdn-cgi/trace').now();

// Your own backend, with a custom parser
final custom = await NtpClient(
  apiUrl: 'https://api.example.com/time',
  parseResponse: (response) {
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return DateTime.parse(json['utc_datetime'] as String);
  },
).now();

// The same settings for AccurateTime
AccurateTime.configure(apiUrl: 'https://api.example.com/time');
```

### Built-in Response Formats

Without `parseResponse`, the response body is read as one of these formats:

| Format | Example |
|---|---|
| RFC 1123 HTTP date | `Wed, 14 Oct 2026 08:00:00 GMT` |
| Cloudflare trace | `ts=1760428800.123` |
| Unix timestamp (seconds or milliseconds) | `1760428800` · `1760428800123` |
| ISO-8601 (read as UTC when it has no zone) | `2026-10-14T08:00:00.500Z` |
| HTTP `Date` header (last resort) | `Date: Wed, 14 Oct 2026 08:00:00 GMT` |

> [!WARNING]
> **The endpoint must allow cross-origin requests (CORS)**, otherwise the browser blocks the response. The `Date` header is only readable cross-origin if the server also sends `Access-Control-Expose-Headers: Date`.

> [!NOTE]
> **Accuracy on the web is about ± 0.5 s.** HTTP time sources usually report whole seconds; the client then assumes the middle of that second (+500 ms), which removes the systematic half-second lag. For better accuracy, point `apiUrl` to an endpoint that returns milliseconds: sub-second values are used as they are, and so is the result of a custom `parseResponse`.

`apiUrl` and `parseResponse` are ignored on native platforms, where the time always comes from `server` over UDP.

---

## 🧯 Error Handling

Every error thrown by the package is an `NtpException`:

```dart
try {
  final response = await NtpClient().query();
} on NtpKissOfDeathException catch (e) {
  print('The server refuses to serve us: ${e.code}');   // RATE, DENY, RSTR...
} on NtpTimeoutException catch (e) {
  print('No answer within ${e.duration}');
} on NtpException catch (e) {
  print('${e.message} (cause: ${e.cause})');
}
```

| Exception | Thrown when |
|---|---|
| `NtpException` | Base class: DNS failure, socket error, HTTP error status, unreadable response, unsynchronized server. `cause` holds the underlying error. |
| `NtpTimeoutException` | The source did not answer within `timeout`. Also a `TimeoutException`. |
| `NtpKissOfDeathException` | The server answered with a Kiss-o'-Death packet. `code` holds the kiss code. |

`NtpException` implements `Exception` and `NtpTimeoutException` implements `TimeoutException`, so handlers written for earlier versions keep working.

> [!TIP]
> `AccurateTime.now()` does not throw by default: it falls back to the device time. Pass `allowFallback: false` to get these exceptions instead. `AccurateTime.nowSync()` never throws; a failed background sync is reported by `AccurateTime.lastFailedAttempt`.

---

## 🔄 Migration Guide (v1.5.x ➔ v1.6.x)

No code change is required to upgrade. A few behaviours are different:

| Behaviour | v1.5.x | v1.6.x |
|---|---|---|
| `cachedOffset` after a failed first sync | `Duration.zero` | `null` |
| `restoreCache()` | Counted as a fresh sync for the whole `syncInterval` | Provisional: the first `now()` still contacts the network |
| `isTampered` | `true` on any divergence, including device sleep | `true` only for a proven backward change; use `isSynchronized` for trust |
| `onClockTampered` | One event per read while diverged | One event per confirmed change |
| `now(allowFallback: false)` during the retry cooldown | Returned the device time | Throws `NtpException` |
| Multi-sample burst with a failing sample | Kept sending, one timeout per sample | Ends at the first failure |
| Default web endpoint | Postman Echo (blocked by CORS) | Cloudflare trace |
| `stratum` on the web | `1` | `0` (not an NTP source) |
| Minimum Dart SDK | `3.1.2` (declared) | `3.4.0` |

### Deprecated APIs

| Deprecated | Use instead |
|---|---|
| `NtpServer.url` | `NtpServer.host` |
| `AccurateTime.lastSyncTimeOrNull` | `AccurateTime.lastSyncTime` |
| `import 'package:ntp_dart/models/...'` | `import 'package:ntp_dart/ntp_dart.dart'` |

The deprecated APIs keep working and will be removed in 2.0.0. See the [changelog](CHANGELOG.md) for the full list of changes.

---

## 📄 API Reference

### `NtpServer` Enum

| Value | `host` |
|---|---|
| `NtpServer.google` | `time.google.com` |
| `NtpServer.cloudflare` | `time.cloudflare.com` |
| `NtpServer.facebook` | `time.facebook.com` |
| `NtpServer.microsoft` | `time.windows.com` |
| `NtpServer.apple` | `time.apple.com` |
| `NtpServer.nist` | `time.nist.gov` |
| `NtpServer.pool` | `pool.ntp.org` |

### `NtpClient`

| Parameter / Method | Type | Description | Default |
|---|---|---|---|
| `server` | `String` | NTP server hostname or IP (native platforms). | `'pool.ntp.org'` |
| `port` | `int` | NTP port (native platforms). | `123` |
| `timeout` | `int` | Timeout of a single request, in seconds. | `5` |
| `isUtc` | `bool` | Return UTC (`true`) or local time (`false`). | `false` |
| `apiUrl` | `String?` | CORS-enabled time API URL (**web only**). | Cloudflare trace |
| `parseResponse` | `Function?` | Parser callback for `apiUrl` (**web only**). | Built-in parser |
| `endpoint` | `String` | The source actually queried (`host:port` or URL). | n/a |
| `now()` | `Future<DateTime>` | Fetches the latency-compensated time. | n/a |
| `query({samples})` | `Future<NtpResponse>` | Fetches the time with full telemetry and optional multi-sample filtering. | `samples: 1` |

### `AccurateTime` Static Methods

| Method | Return Type | Description |
|---|---|---|
| `configure({...})` | `void` | Sets the servers, port, timeout, samples, intervals, and web endpoint used by every call. Omitted arguments keep their value. |
| `now({...})` | `Future<DateTime>` | Returns the accurate time. Syncs if the cache is missing, expired, no longer trusted, or `forceRefresh` is `true`. |
| `nowSync({...})` | `DateTime` | Returns the accurate time at once. Starts a background sync if needed. |
| `query({...})` | `Future<NtpResponse>` | Returns the accurate time with full telemetry. Throws if it has to sync and cannot. |
| `stream({interval, ...})` | `Stream<DateTime>` | Emits the accurate time periodically. |
| `nowToIsoString({...})` | `Future<String>` | Returns the accurate time as an ISO 8601 string (UTC by default). |
| `restoreCache({offset, syncTime})` | `void` | Restores a provisional offset for offline-first startup. |
| `clearCache()` | `void` | Clears the offset, telemetry, and failure state, and discards in-flight syncs. |
| `setSyncInterval(duration)` | `void` | Same as assigning `syncInterval`. |
| `setRetryCooldown(duration)` | `void` | Same as assigning `retryCooldown`. |

The reading methods accept `isUtc`, `server`, `customServer`, `fallbackServers`, `port`, `timeout`, and `samples`. `now()` and `nowToIsoString()` also accept `forceRefresh` and `allowFallback`; `query()` accepts `forceRefresh`.

### `AccurateTime` Properties

| Property | Type | Description |
|---|---|---|
| `isSynchronized` | `bool` | `true` when the time is backed by a sync that is fresh and consistent with the device clocks. |
| `isTampered` | `bool` | `true` when a backward clock change was proven since the last sync. |
| `onClockTampered` | `Stream<Duration>` | Confirmed clock changes (positive = forward, negative = backward). |
| `cachedOffset` | `Duration?` | Offset applied to the device clock, `null` until measured or restored. |
| `lastSyncDetails` | `NtpResponse?` | Telemetry of the last successful sync. |
| `lastSyncTime` | `DateTime?` | Local time of the last successful sync. |
| `lastFailedAttempt` | `DateTime?` | Local time of the last failed sync. |
| `syncInterval` | `Duration` | Maximum age of a sync before a new one is required (default 60 minutes). Settable. |
| `retryCooldown` | `Duration` | Wait after a failed sync before retrying (default 15 seconds). Settable. |

---

## 🆚 Platform & Feature Matrix

| Capability | Android | iOS | macOS | Windows | Linux | Web & WASM |
|---|:---:|:---:|:---:|:---:|:---:|:---:|
| **Transport** | UDP | UDP | UDP | UDP | UDP | HTTP |
| **Typical Accuracy** | a few ms | a few ms | a few ms | a few ms | a few ms | ± 0.5 s |
| **Offset Cache & Auto-Resync** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Multi-Sample Lowest-RTT Filtering** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Multi-Server Failover** | ✅ | ✅ | ✅ | ✅ | ✅ | One endpoint |
| **RFC 5905 Telemetry (stratum, root delay)** | ✅ | ✅ | ✅ | ✅ | ✅ | Offset & RTT |
| **Clock Change Detection** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Live Clock Stream** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Offline Offset Restore** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

---

## 🏆 Comparison with Legacy `ntp` Packages

| Capability | `ntp_dart` | Legacy `ntp` Package | Device `DateTime.now()` |
|---|:---:|:---:|:---:|
| **Android, iOS, macOS, Windows, Linux** | ✅ | ✅ | ✅ |
| **Web & WASM Support** | ✅ | ❌ (Throws `SocketException`) | ✅ |
| **Zero `intl` Version Conflicts** | ✅ | ❌ | ✅ |
| **Built-in Offset Cache & Auto-Sync** | ✅ | ❌ (Manual) | ❌ |
| **System Clock Change Detection** | ✅ | ❌ | ❌ (Easily spoofed) |
| **Multi-Server Failover & Lowest-RTT Filtering** | ✅ | ❌ | ❌ |
| **RFC 5905 Anti-Spoofing & Year 2036 Rollover** | ✅ | ❌ | ❌ |

---

## ❓ Frequently Asked Questions (FAQ)

### How do I get the real time in Flutter without trusting the device clock?
Call `await AccurateTime.now()`. The package asks an NTP server for the time, stores the offset between the server and the device clock, and applies it to every later read. Use `AccurateTime.nowSync()` when you cannot `await`, for example inside `build`.

### Does `ntp_dart` work on Flutter Web and WASM (`--wasm`)?
Yes. The UDP client is isolated behind a conditional `dart.library.js_interop` import, and on the web the time is read from a CORS-enabled HTTP endpoint (Cloudflare trace by default). See [Web & WASM](#-web--wasm) for custom endpoints and accuracy.

### How can I detect if the user changed the device date or time?
Listen to `AccurateTime.onClockTampered`, or check `AccurateTime.isTampered` and `AccurateTime.isSynchronized`. To block cheating on daily rewards, trials, or countdowns, read the time with `AccurateTime.now(allowFallback: false)`: it only returns a value backed by a real synchronization and throws otherwise. See [Clock Change Detection](#-clock-change-detection).

### How accurate is the time?
Over UDP the result is typically within a few milliseconds of the server on a stable connection, and `samples: 3` filters out slow, less accurate measurements. On the web the accuracy is about ± 0.5 s, because HTTP time sources report whole seconds.

### What happens when the device is offline?
`AccurateTime.now()` returns the device time plus the last known offset, and retries after `retryCooldown`. `AccurateTime.isSynchronized` is `false` until a synchronization succeeds. Pass `allowFallback: false` if you prefer an exception.

### Do I need any native setup or permission?
The package is pure Dart, but the app must be allowed to use the network. On **Android**, release builds need `<uses-permission android:name="android.permission.INTERNET"/>` in `AndroidManifest.xml`. On **macOS**, sandboxed apps need the `com.apple.security.network.client` entitlement. iOS, Windows, and Linux need nothing. Networks that block UDP port 123 prevent NTP queries: handle it with the fallback or strict mode described above.

### How often does it contact the server?
Once when the cache is empty, then once every `syncInterval` (60 minutes by default), plus once whenever the device clock stops being consistent. Each synchronization sends one request per sample, and concurrent calls share the same synchronization.

---

## 🤝 Contributing & License

Contributions, feature requests, and issues are always welcome! Feel free to check the [Issues](https://github.com/enzo-desimone/ntp_dart/issues) page.

Released under the [MIT License](https://opensource.org/licenses/MIT).

<p align="center">
  <sub>Built with ❤️ by <a href="https://github.com/enzo-desimone">Enzo De Simone</a></sub>
</p>
