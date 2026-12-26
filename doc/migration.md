# 🔄 Migration

| You use                                   | Read                                                                                   |
| ----------------------------------------- | -------------------------------------------------------------------------------------- |
| 1.6                                       | Nothing to do. When you have time: [names that will go away](#names-that-will-go-away) |
| 1.5                                       | [From 1.5](#from-15)                                                                   |
| 1.2, 1.3 or 1.4                           | [From 1.2, 1.3 or 1.4](#from-12-13-or-14), then [From 1.5](#from-15)                   |
| 1.0 or 1.1                                | [From 1.0 or 1.1](#from-10-or-11), then the other two                                  |
| Another package, [`ntp`](https://pub.dev/packages/ntp) | [From the ntp package](#from-the-ntp-package)                             |

Code written for any 1.x version still compiles. What changes is how it behaves. You need Dart 3.4 or later.

---

## From 1.5

| What                                         | In 1.5                                     | Now                                                                           |
| -------------------------------------------- | ------------------------------------------ | ----------------------------------------------------------------------------- |
| `isTampered`                                 | `true` for any doubt, also after a sleep   | `true` only if the clock was moved back. For a doubt, look at `isSynchronized` |
| `onClockTampered`                            | One event at every read                    | One event for each change, with how much the clock moved                      |
| `restoreCache()`                             | Trusted for the whole `syncInterval`       | Used at once, but the first `now()` still asks a server                       |
| `cachedOffset`, if the first request fails   | `Duration.zero`                            | `null`                                                                        |
| `now(allowFallback: false)`, after a failure | For 15 seconds, the time of the device     | An `NtpException`                                                             |
| `samples`, if a server is silent             | Waited once for each sample                | Stops at the first failure                                                    |
| `stratum` on the web, or after `restoreCache()` | `1`                                     | `0`: it is not an NTP server                                                  |
| The web                                      | Asked Postman Echo, which browsers block   | Asks Cloudflare                                                               |

Two of them may need a change in your code.

**If you use `isTampered` to protect something**, a clock moved forward no longer turns it on. Ask if the time can be trusted instead:

```dart
// Before: if (AccurateTime.isTampered) refuse();
if (!AccurateTime.isSynchronized) refuse();
```

`isSynchronized` is also `false` before the first answer: call `await AccurateTime.now()` first. Even better, use [`allowFallback: false`](clock-changes.md#protect-a-reward-or-a-trial).

**If you compare `cachedOffset` with zero** to know if there is a time, compare it with `null`:

```dart
// Before: if (AccurateTime.cachedOffset == Duration.zero) ...
if (AccurateTime.cachedOffset == null) showDeviceTimeWarning();
```

The errors have their own types now, but `on Exception` and `on TimeoutException` still catch them. See [the errors](servers.md#the-errors).

You can also remove repeated arguments, and set them once:

```dart
// Before, in every call:
// AccurateTime.now(server: NtpServer.cloudflare, samples: 3);
AccurateTime.configure(server: NtpServer.cloudflare, samples: 3);
final now = await AccurateTime.now();
```

---

## From 1.2, 1.3 or 1.4

**A silent server.** In 1.2, and in 1.3 on the web, a timeout was a plain `Exception`. Now it is an `NtpTimeoutException`, which is also a `TimeoutException`. Look at the type, not at the text of the message.

**The default server.** In 1.2, `AccurateTime` asked `pool.ntp.org`. Since 1.3 it asks Google. To go back:

```dart
AccurateTime.configure(server: NtpServer.pool);
```

`NtpClient` still uses `pool.ntp.org`.

**After a failure.** Up to 1.3, a first request without an answer left you with the time of the device for one hour. Since 1.4 the package tries again after 15 seconds: it is `retryCooldown`.

**The `intl` package.** Since 1.5 it is not a dependency anymore. If your app uses it, add it to your own `pubspec.yaml`.

---

## From 1.0 or 1.1

The time was always in UTC. Since 1.2 it is **in the time zone of the user**, unless you say otherwise. If you save it, compare it or send it to a server as text, ask for UTC:

```dart
// Before: await NtpClient().now()
await const NtpClient(isUtc: true).now();

// Before: await AccurateTime.now()
await AccurateTime.now(isUtc: true);

// Before: AccurateTime.nowSync()
AccurateTime.nowSync(isUtc: true);
```

`nowToIsoString()` is still in UTC.

---

## From the `ntp` package

| `ntp`                                         | `ntp_dart`                                                  |
| --------------------------------------------- | ----------------------------------------------------------- |
| `NTP.now()`                                   | `AccurateTime.now()`                                        |
| `NTP.getNtpOffset()`, in milliseconds         | `(await AccurateTime.query()).offset.inMilliseconds`        |
| `lookUpAddress: 'ntp.example.com'`            | `customServer: 'ntp.example.com'`                           |
| `lookUpAddress: 'time.apple.com'`             | `server: NtpServer.apple`, or `customServer` as above       |
| `timeout: Duration(seconds: 3)`               | `timeout: 3`                                                |
| `localTime`                                   | Not needed                                                  |

```dart
// Before:
// final offset = await NTP.getNtpOffset(localTime: DateTime.now());
// final now = DateTime.now().add(Duration(milliseconds: offset));
final now = await AccurateTime.now();
```

Two things are different:

- `NTP.now()` asks a server every time. `AccurateTime.now()` asks once, and remembers the offset. If you want one request for each call, use `NtpClient().now()`.
- Without a network, `NTP.now()` throws. `AccurateTime.now()` gives you the time of the device: for an error, pass `allowFallback: false`.

What you get more: the web, more than one server, a live clock, and [changes of the clock](clock-changes.md).

---

## Names that will go away

They still work, and will be removed in 2.0.0:

| Old                                      | New                                           |
| ---------------------------------------- | --------------------------------------------- |
| `NtpServer.google.url`                   | `NtpServer.google.host`                       |
| `AccurateTime.lastSyncTimeOrNull`        | `AccurateTime.lastSyncTime`, which can be `null` |
| `import 'package:ntp_dart/models/...'`   | `import 'package:ntp_dart/ntp_dart.dart'`     |

The [changelog](../CHANGELOG.md) has every change, version by version.
