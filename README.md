# 🌐 NTP Dart

<div align="center">

<img src="https://raw.githubusercontent.com/enzo-desimone/ntp_dart/master/example/ntp-dart.webp" alt="NTP Dart" width="400" style="border-radius: 20px; box-shadow: 0 4px 8px rgba(0,0,0,0.1);" />

**The Reliable Cross-Platform Time Synchronization (NTP / SNTP) Plugin for Flutter & Dart**

[![Pub Version](https://img.shields.io/pub/v/ntp_dart?style=flat-square&logo=dart&color=0175C2)](https://pub.dev/packages/ntp_dart)
[![Pub Monthly Downloads](https://img.shields.io/pub/dm/ntp_dart?style=flat-square&logo=dart&color=0175C2)](https://pub.dev/packages/ntp_dart)
[![Pub Likes](https://img.shields.io/pub/likes/ntp_dart?style=flat-square&logo=flutter&color=02569B)](https://pub.dev/packages/ntp_dart)
[![Pub Points](https://img.shields.io/pub/points/ntp_dart?style=flat-square&logo=dart&color=0175C2)](https://pub.dev/packages/ntp_dart/score)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue?style=flat-square)](https://pub.dev/packages/ntp_dart/license)

</div>

---

**NTP Dart** gives your application an **accurate UTC and local time that does not depend on the device clock settings**, and tells you when that clock is changed. It handles the cross-platform differences (UDP on Mobile/Desktop/Server, HTTP on Web/WASM) and unstable networks for you.

### 🚀 Why choose `ntp_dart`?

- **🛠 Cross-Platform & Zero Conflicts:** Native UDP NTP/SNTP on **Mobile/Desktop/Server**, HTTP on **Web & WASM** with **zero `intl` dependency** (never conflicts with `flutter_localizations`).
- **⚡ Accurate:** Microsecond-precision integer math, monotonic round-trip latency compensation, and **Multi-Sample Burst Filtering** (`samples: N`) over UDP.
- **📊 Full RFC 5905 Telemetry:** Query complete `NtpResponse` diagnostics (`offset`, `roundTripDelay`, `stratum`, `leapIndicator`, `referenceId`, `rootDelay`, `rootDispersion`).
- **🛡 Robust & Tamper-Evident:** Random 64-bit request nonce and source-address check against spoofing, Kiss-o'-Death handling, Stratum & Leap checks, Year 2036 Era 1 rollover, plus **clock change detection** against a monotonic clock (`onClockTampered` / `isTampered` / `isSynchronized`).
- **🔋 Offline-First & Resilient:** Offset-based cache with multi-server automatic failover (`fallbackServers`), retry cooldowns, and cold-boot cache hydration (`restoreCache`).
- **⏱️ Reactive Clock Stream:** Built-in `AccurateTime.stream()` for live clocks, auctions, and TOTP timers.
- **🧯 Typed Errors:** `NtpException`, `NtpTimeoutException`, and `NtpKissOfDeathException` instead of generic exceptions.

---

## ⚖️ `ntp_dart` vs Legacy `ntp` Packages

| Capability | `ntp_dart` | Legacy `ntp` Package | Device `DateTime.now()` |
|:-----------|:----------:|:--------------------:|:-----------------------:|
| **Android, iOS, macOS, Windows, Linux** | ✅ | ✅ | ✅ |
| **Web & WASM Support** | ✅ | ❌ (Throws `SocketException`) | ✅ |
| **Zero `intl` Version Conflicts** | ✅ | ❌ | ✅ |
| **Built-in Offset Cache & Auto-Sync (`AccurateTime`)** | ✅ | ❌ (Manual) | ❌ |
| **System Clock Change Detection (`onClockTampered`)** | ✅ | ❌ | ❌ (Easily spoofed) |
| **Multi-Server Failover & Lowest-RTT Filtering** | ✅ | ❌ | ❌ |
| **RFC 5905 Anti-Spoofing & Year 2036 Rollover** | ✅ | ❌ | ❌ |

---

## 📱 Platform Support

| | Android | iOS | macOS | Windows | Linux | Web / WASM |
|:--|:-------:|:---:|:-----:|:-------:|:-----:|:----------:|
| **Support** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Transport** | UDP | UDP | UDP | UDP | UDP | HTTP |
| **Typical accuracy** | a few ms | a few ms | a few ms | a few ms | a few ms | ± 0.5 s |

Browsers cannot open UDP sockets, so on the web the time is read from an HTTP endpoint. Those endpoints report whole seconds, which bounds the accuracy to about half a second ([details](#-web-specific-configuration)).

---

## 📦 Installation

Add the dependency to your `pubspec.yaml`:

```yaml
dependencies:
  ntp_dart: ^1.6.0
```

Run installation:
```bash
flutter pub get
```

Import in your project:
```dart
import 'package:ntp_dart/ntp_dart.dart';
```

Requires Dart 3.4 or later.

---

## 🛠 Usage

### 1️⃣ Direct Network Fetch
Get the current time directly from the server. Ideal for one-off checks.

```dart
// Standard NTP fetch (pool.ntp.org)
final DateTime now = await NtpClient().now();

// Direct fetch with full RFC 5905 telemetry (offset, RTT, stratum, etc.)
final NtpResponse response = await NtpClient().query(samples: 3);
```

With `samples: N` the client takes up to N measurements and keeps the one with the lowest round-trip delay. The burst ends at the first failed measurement, so an unreachable server costs a single timeout.

#### 🌐 Web Specific Configuration
On the web, `NtpClient` reads the time from the Cloudflare trace endpoint (`https://www.cloudflare.com/cdn-cgi/trace`) by default. `server` and `port` are ignored.

To use another endpoint, set `apiUrl`. Two things to know:

- **The endpoint must allow cross-origin requests (CORS)**, otherwise the browser blocks the response.
- Without `parseResponse`, the body is read by the built-in parser: RFC 1123 HTTP dates, Cloudflare trace (`ts=...`), Unix timestamps (seconds or milliseconds), and ISO-8601 strings (read as UTC when they carry no zone). The HTTP `Date` header is used as a last resort, but browsers only expose it cross-origin if the server sends `Access-Control-Expose-Headers: Date`.

```dart
import 'dart:convert';

// A CORS-enabled endpoint understood by the built-in parser
final time = await NtpClient(apiUrl: 'https://1.1.1.1/cdn-cgi/trace').now();

// Your own backend, with a custom parser
final customWebTime = await NtpClient(
  apiUrl: 'https://api.example.com/time',
  parseResponse: (response) {
    return DateTime.parse(jsonDecode(response.body)['utc_datetime']);
  },
).now();
```

**Accuracy on the web.** When the source reports whole seconds, the client assumes the middle of that second (+500 ms). This removes the systematic half-second lag and keeps the error within ± 0.5 s. For better accuracy, point `apiUrl` to an endpoint that returns milliseconds: sub-second values are used as they are, and so is anything returned by a custom `parseResponse`.

`apiUrl` and `parseResponse` are ignored on native platforms, where the time always comes from `server` over UDP.

---

### 2️⃣ Synchronized & Cached Time (Recommended)
Use `AccurateTime` to maintain a synced clock without spamming network requests. It measures the offset between the server and the device clock once, then answers from that cache until `syncInterval` has passed.

**Configure once at startup (optional):**
```dart
AccurateTime.configure(
  server: NtpServer.cloudflare,
  fallbackServers: [NtpServer.google, NtpServer.apple],
  customFallbackServers: ['ntp.example.org'],
  samples: 3,
  syncInterval: const Duration(minutes: 15),
  // Web only:
  apiUrl: 'https://api.example.com/time',
);
```

**Async (checks cache, syncs if needed):**
```dart
// Uses the configured servers (Google NTP by default)
final DateTime now = await AccurateTime.now();

// Per-call arguments override the configuration
final DateTime strictTime = await AccurateTime.now(
  server: NtpServer.cloudflare,
  fallbackServers: [NtpServer.google, NtpServer.apple],
  samples: 3,
  forceRefresh: true,
  allowFallback: false,
);
```

> The server arguments only choose the source contacted **when a synchronization is needed**. The cache is shared: a fresh cache is returned whatever server is named.

**Sync (returns cache immediately, syncs in background):**
```dart
final DateTime now = AccurateTime.nowSync();
```

**Fallback vs strict mode:**
```dart
// Default: if no server answers, returns the device time plus the last known offset
final DateTime bestEffort = await AccurateTime.now();

// Strict: returns only a time backed by a successful synchronization, throws otherwise
final DateTime trusted = await AccurateTime.now(allowFallback: false);

// Or check it yourself
if (AccurateTime.isSynchronized) { /* ... */ }
```

**Sync interval and retry cooldown:**
```dart
AccurateTime.syncInterval = const Duration(minutes: 15);  // default: 60 minutes
AccurateTime.retryCooldown = const Duration(seconds: 30); // default: 15 seconds
```

**Clear Cache:**
```dart
AccurateTime.clearCache();
```

---

### 3️⃣ Full NTP Telemetry (`NtpResponse`)
Inspect detailed network and clock diagnostics via `AccurateTime.query()` or `NtpClient().query()`:

```dart
final NtpResponse telemetry = await AccurateTime.query(samples: 3);

print('Accurate Time: ${telemetry.dateTime}');
print('Clock Offset:  ${telemetry.offset.inMilliseconds} ms');
print('Net RTT Delay: ${telemetry.roundTripDelay.inMilliseconds} ms');
print('Stratum:       ${telemetry.stratum} (Ref: ${telemetry.referenceId})');
```

`stratum` is `0` (unspecified) when the time did not come from an NTP server: on the web (`referenceId: 'WEB'`) and for a restored offset (`referenceId: 'CACH'`).

---

### 4️⃣ Live Clock Stream & Clock Change Detection
Build real-time UIs and find out when the device clock is changed:

```dart
// Emit accurate time every second
AccurateTime.stream(interval: const Duration(seconds: 1), isUtc: true).listen((utcNow) {
  print('Live UTC Tick: $utcNow');
});

// Emits once per confirmed change, with the amount the clock moved
AccurateTime.onClockTampered.listen((Duration change) {
  print('⚠️ Device clock moved by ${change.inSeconds}s');
});
```

Every read cross-checks the device clock against a monotonic clock:

| What happened | Returned time | `isSynchronized` | `isTampered` | `onClockTampered` |
|:--------------|:--------------|:----------------:|:------------:|:------------------|
| Clock moved **backwards** | Stays correct (recomputed from the monotonic clock, no network needed) | `true` | `true` until the next sync | Emits on the first read |
| Clock moved **forwards** | Corrected by the next sync | `false` until the next sync | `false` | Emits after the next successful sync |
| Device **suspended** (sleep) | Unaffected | `false` until the next sync | `false` | Nothing |

A clock moved forwards and a suspended device look identical from inside the app (on Android and Linux the monotonic clock stops during sleep), so only a new synchronization can tell them apart. **While offline, a forward change therefore goes undetected** and `now()` keeps returning the device time plus the last offset. If that is not acceptable, use `now(allowFallback: false)` or check `isSynchronized` before trusting the time.

Differences below 2 seconds (plus 0.05% of the time elapsed since the last sync, to allow for clock drift) are tolerated and not reported.

---

### 5️⃣ Offline Cold-Boot Cache Persistence
Hydrate a previously saved offset (e.g. from `SharedPreferences`) so `nowSync()` is accurate from the first frame:

```dart
// After a successful sync, persist the offset
if (AccurateTime.isSynchronized) {
  await prefs.setInt('ntp_offset_us', AccurateTime.cachedOffset!.inMicroseconds);
}

// On app startup
AccurateTime.restoreCache(offset: Duration(microseconds: savedOffsetUs));
```

A restored offset is **provisional**: the device clock may have been changed while the app was closed, so `isSynchronized` stays `false` and the first `now()` (or the background sync started by `nowSync()`) still contacts the network. If the device is offline, the restored offset keeps being used.

---

### 6️⃣ Error Handling
Every error thrown by the package is an `NtpException`:

```dart
try {
  final response = await NtpClient().query();
} on NtpKissOfDeathException catch (e) {
  print('The server refuses to serve us: ${e.code}'); // RATE, DENY, RSTR...
} on NtpTimeoutException catch (e) {
  print('No answer within ${e.duration}');
} on NtpException catch (e) {
  print('${e.message} (cause: ${e.cause})');
}
```

`NtpTimeoutException` also implements `TimeoutException`, and `NtpException` implements `Exception`, so handlers written for earlier versions keep working.

---

## 📘 API Reference

### `NtpServer`
An enum containing popular, highly reliable NTP servers. `host` returns the hostname:
* `NtpServer.google` (`'time.google.com'`)
* `NtpServer.cloudflare` (`'time.cloudflare.com'`)
* `NtpServer.facebook` (`'time.facebook.com'`)
* `NtpServer.microsoft` (`'time.windows.com'`)
* `NtpServer.apple` (`'time.apple.com'`)
* `NtpServer.nist` (`'time.nist.gov'`)
* `NtpServer.pool` (`'pool.ntp.org'`)

---

### `NtpClient`
The core client for fetching time directly.

| Parameter / Method | Type | Description | Default |
|:----------|:-----|:------------|:--------|
| `server` | `String` | NTP server hostname or IP (Mobile/Desktop) | `'pool.ntp.org'` |
| `port` | `int` | NTP Port (Mobile/Desktop) | `123` |
| `timeout` | `int` | Timeout of a single request, in seconds | `5` |
| `isUtc` | `bool` | Return UTC (`true`) or Local (`false`) | `false` |
| `apiUrl` | `String?` | CORS-enabled time API URL (**Web Only**) | `null` (Cloudflare trace) |
| `parseResponse`| `Function?` | Parser callback for `apiUrl` (**Web Only**) | `null` (built-in parser) |
| `endpoint` | `String` | The source actually queried (`host:port` or URL) | — |
| `now()` | `Future<DateTime>` | Fetches accurate latency-compensated `DateTime` | — |
| `query({int samples = 1})` | `Future<NtpResponse>` | Fetches full RFC 5905 telemetry with optional multi-sample filtering | — |

---

### `NtpResponse`
Telemetry returned by `NtpClient().query()` and `AccurateTime.query()`:

| Field | Type | Description |
|:------|:-----|:------------|
| `dateTime` | `DateTime` | Latency-compensated accurate time |
| `offset` | `Duration` | Measured clock offset (`serverTime - localTime`) |
| `roundTripDelay` | `Duration` | Net round-trip network delay |
| `server` | `String` | Responding server hostname or API URL |
| `stratum` | `int` | Server stratum level (`1` = primary reference, `0` = not an NTP source) |
| `leapIndicator` | `int` | Leap second warning indicator (`0`, `1`, or `2`) |
| `referenceId` | `String?` | Reference ID (e.g. `'GOOG'`, `'LOCL'`, or IPv4) |
| `rootDelay` | `Duration` | Total round-trip delay to primary reference source |
| `rootDispersion` | `Duration` | Maximum error relative to primary reference source |

`NtpResponse` compares by value and has a `copyWith()`.

---

### `AccurateTime`
Singleton helper for caching, failover, streaming, and clock change detection:

| Method / Getter | Description |
|:-------|:------------|
| `configure({NtpServer? server, String? customServer, List<NtpServer>? fallbackServers, List<String>? customFallbackServers, int? port, int? timeout, int? samples, String? apiUrl, parseResponse, Duration? syncInterval, Duration? retryCooldown})` | Sets the defaults used by every call. Omitted arguments keep their value. |
| `now({bool isUtc = false, NtpServer? server, String? customServer, List<NtpServer>? fallbackServers, int? port, int? timeout, int? samples, bool forceRefresh = false, bool allowFallback = true})` | Returns `Future<DateTime>`. Syncs if the cache is missing, expired, no longer trusted, or force-refreshed. |
| `query({bool isUtc = false, NtpServer? server, String? customServer, List<NtpServer>? fallbackServers, int? port, int? timeout, int? samples, bool forceRefresh = false})` | Returns `Future<NtpResponse>` with full RFC 5905 telemetry. Throws if it has to sync and cannot. |
| `nowSync({bool isUtc = false, NtpServer? server, String? customServer, List<NtpServer>? fallbackServers, int? port, int? timeout, int? samples})` | Returns `DateTime` immediately. Triggers a background sync if needed. |
| `stream({Duration interval = const Duration(seconds: 1), bool isUtc = false, ...})` | Emits accurate `DateTime` ticks periodically. |
| `nowToIsoString({...})` | Returns accurate time formatted as an ISO 8601 string (UTC by default). |
| `restoreCache({required Duration offset, DateTime? syncTime})` | Hydrates a provisional offset for offline-first cold startup. |
| `syncInterval` / `setSyncInterval(Duration)` | Maximum age of a sync before a new one is required (default 60m). |
| `retryCooldown` / `setRetryCooldown(Duration)` | Wait after a failed sync before retrying (default 15s). |
| `clearCache()` | Clears cached offset, telemetry, failure state, and discards in-flight syncs. |
| `cachedOffset` / `lastSyncDetails` | Current `Duration?` offset (`null` until measured or restored) and `NtpResponse?` telemetry. |
| `isSynchronized` | `true` when the time is backed by a sync that is fresh and consistent with the device clocks. |
| `isTampered` / `onClockTampered` | Proven backward clock change since the last sync / stream of confirmed clock changes. |
| `lastSyncTime` / `lastFailedAttempt` | Timestamps of last successful or failed synchronization. |

---

### Exceptions

| Type | Thrown when |
|:-----|:------------|
| `NtpException` | Base class: DNS failure, socket error, HTTP error status, unreadable response, unsynchronized server. `cause` holds the underlying error. |
| `NtpTimeoutException` | The source did not answer within `timeout`. Also a `TimeoutException`. |
| `NtpKissOfDeathException` | The server answered with a Kiss-o'-Death packet. `code` holds the kiss code. |

---

## 🔄 Migrating from 1.5.x

No code change is required. A few behaviours are different:

- After a failed first sync `AccurateTime.cachedOffset` is `null`, no longer `Duration.zero`.
- `restoreCache()` no longer counts as a synchronization: the first `now()` still contacts the network.
- `isTampered` only reports proven (backward) changes; use `isSynchronized` to know whether the time can be trusted right now.
- `now(allowFallback: false)` also throws during the retry cooldown, instead of returning the device time.
- A multi-sample burst ends at the first failed sample.
- On the web the default endpoint is Cloudflare trace, and `stratum` is `0`.
- `NtpServer.url`, `AccurateTime.lastSyncTimeOrNull`, and the `package:ntp_dart/models/...` import paths are deprecated in favour of `NtpServer.host`, `AccurateTime.lastSyncTime`, and `package:ntp_dart/ntp_dart.dart`.

See the [changelog](CHANGELOG.md) for the full list.

---

## 💡 Use Cases

- 🔐 **Authentication & TOTP:** Validate JWTs and generate 2FA codes with server-grade accuracy.
- 🎰 **Gaming & Contests:** Guard daily rewards with `now(allowFallback: false)` and react to clock changes via `onClockTampered`.
- ⏱️ **Live Auctions & Flash Sales:** Drive synchronized countdowns using `AccurateTime.stream()`.
- 📜 **Financial & Audit Trails:** Consistent timestamps and stratum telemetry across distributed devices.

---

## 🤝 Contributing

We welcome contributions! Please check the [issues](https://github.com/enzo-desimone/ntp_dart/issues) or submit a [PR](https://github.com/enzo-desimone/ntp_dart/pulls).

---

<div align="center">
  <sub>Built with ❤️ by <a href="https://github.com/enzo-desimone">Enzo De Simone</a></sub>
</div>
