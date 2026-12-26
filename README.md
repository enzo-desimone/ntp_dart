# 🏁 NTP Dart

<p align="center">
  <img src="example/ntp-dart.webp" alt="NTP Dart, for Android, iOS, macOS, Web, Windows and Linux: Cloudflare, Apple and Google race to tell the time, and your phone arrives 2.3 seconds late" width="820" />
</p>

<p align="center">
  <a href="https://pub.dev/packages/ntp_dart"><img src="https://img.shields.io/pub/v/ntp_dart?style=for-the-badge&logo=dart&color=071D49" alt="Pub Version" /></a>
  <a href="https://pub.dev/packages/ntp_dart/score"><img src="https://img.shields.io/pub/points/ntp_dart?style=for-the-badge&color=071D49" alt="Pub Points" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-333333?style=for-the-badge" alt="License" /></a>
</p>

Get the **real time** in Flutter and Dart, even if the clock of the device is **wrong**, or somebody has **changed it**. It asks a time server once, with the NTP protocol, then answers at once.

```dart
final now = await AccurateTime.now();
```

- **⚡ One request, then instant**: it remembers how far the device clock is from the real time, and checks again every hour.
- **🕵️ It notices who cheats**: moving the clock of the phone does not move yours.
- **🛟 Never stuck**: if a server does not answer, it tries the next one. Offline, you choose between the best guess and an error.
- **🎯 Precise**: a few milliseconds from the server, on a good connection.
- **🪶 Only Dart**: no native code, so it also works in servers and command line tools.

---

## 📱 Supported Platforms

| Platform              | How it asks for the time | Typical error  | What you need                                    |
| --------------------- | ------------------------ | -------------- | ------------------------------------------------ |
| Android               | NTP, over UDP            | A few ms       | [The internet permission](#2-allow-the-network)  |
| iOS                   | NTP, over UDP            | A few ms       | Nothing                                          |
| macOS                 | NTP, over UDP            | A few ms       | [The network entitlement](#2-allow-the-network)  |
| Windows, Linux        | NTP, over UDP            | A few ms       | Nothing                                          |
| Web, also WASM        | HTTP                     | About 0.5 s    | Nothing                                          |

---

## 🚀 Quick Start

### 1. Install

```bash
flutter pub add ntp_dart
```

It requires Dart 3.4 or later. Without Flutter, use `dart pub add ntp_dart`.

### 2. Allow the network

**Android**, in `android/app/src/main/AndroidManifest.xml`. Debug builds already have it, release builds do not:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

**macOS**, in both `macos/Runner/DebugProfile.entitlements` and `Release.entitlements`:

```xml
<key>com.apple.security.network.client</key>
<true/>
```

### 3. Ask for the time

```dart
import 'package:ntp_dart/ntp_dart.dart';

final now = await AccurateTime.now(); // In the time zone of the user.
final utc = await AccurateTime.now(isUtc: true);
```

The first call goes to the network. The next ones do not, for an hour.

### 4. Read it anywhere

Where you cannot wait, such as in a `build` method:

```dart
final now = AccurateTime.nowSync();
```

It never waits. Before the first answer arrives, it is the time of the device.

### 5. Choose the servers

This is optional: without it, the time comes from Google. Call it once, before the rest:

```dart
AccurateTime.configure(
  server: NtpServer.cloudflare,
  fallbackServers: [NtpServer.google, NtpServer.apple], // If it is silent.
  samples: 3, // Asks three times, and keeps the best answer.
  syncInterval: const Duration(minutes: 15),
);
```

**📖 [The guide to AccurateTime](doc/accurate-time.md)** has every option.

---

## 🕵️ Against Cheaters

Daily rewards, trials, countdowns: users can move the clock of their phone to get there first. With `allowFallback: false` you only get a time that comes from a server, or an error:

```dart
Future<bool> canOpenTheGift(DateTime lastGift) async {
  try {
    final now = await AccurateTime.now(allowFallback: false);
    return now.difference(lastGift) >= const Duration(days: 1);
  } on NtpException {
    return false; // Offline: ask the user to connect.
  }
}
```

You can also know when it happens:

```dart
AccurateTime.onClockTampered.listen((change) {
  final direction = change.isNegative ? 'back' : 'forward';
  print('Somebody moved the clock $direction by ${change.abs()}');
});
```

> [!IMPORTANT]
> A clock moved back is noticed at once. A clock moved forward looks like a phone that was asleep, so it takes a new answer from a server to tell. **📖 [The guide to clock changes](doc/clock-changes.md)** explains what is safe, and what is not.

---

## ⏰ A Live Clock

```dart
StreamBuilder<DateTime>(
  stream: clock, // = AccurateTime.stream(), created once, in initState.
  builder: (context, snapshot) => Text('${snapshot.data ?? '...'}'),
)
```

It ticks every second, or at the `interval` you want. Good for clocks, auctions and one-time codes.

---

## 🔋 Right From the First Frame

Save the offset, and give it back at the next start. The time is right before the network answers, and also offline:

```dart
// After a successful request, for example with shared_preferences.
if (AccurateTime.isSynchronized) {
  await prefs.setInt('offset', AccurateTime.cachedOffset!.inMicroseconds);
}

// When the app starts.
if (prefs.getInt('offset') case final saved?) {
  AccurateTime.restoreCache(offset: Duration(microseconds: saved));
}
```

---

## 🎯 Ask a Server Yourself

`NtpClient` sends one question to one server, and remembers nothing:

```dart
final client = NtpClient(server: NtpServer.apple.host);
final answer = await client.query();

print(answer.dateTime); // The real time.
print(answer.offset); // How far the device is from it.
print(answer.roundTripDelay); // How long the answer took.
```

**📖 [The guide to the servers](doc/servers.md)** has all the fields, the errors, and how to use a server of yours, also on the web.

---

## 📖 Guides

| Guide                                      | What is inside                                                       |
| ------------------------------------------ | -------------------------------------------------------------------- |
| [AccurateTime](doc/accurate-time.md)       | Every method and option, when it uses the network, offline, tests    |
| [Clock changes](doc/clock-changes.md)      | What is noticed, when, and how to protect rewards and trials         |
| [Servers and the web](doc/servers.md)      | The servers, `NtpClient`, the answers, the errors, web endpoints     |
| [Migration](doc/migration.md)              | From every 1.x version, and from the `ntp` package                   |

Every class and option is in the [API reference](https://pub.dev/documentation/ntp_dart/latest/).

---

## 🩺 Troubleshooting

**It always returns the time of the device.** No server has answered, and this is the default behaviour. To see why, call `AccurateTime.now(allowFallback: false)` and read the error. Usually it is [the permission](#2-allow-the-network), or a network that blocks UDP port 123, as some offices and hotels do.

**It works in debug, but not in the Android release.** The internet permission is missing from the main `AndroidManifest.xml`.

**I named another server, but nothing changed.** The time in memory is good for every server. To ask again, pass `forceRefresh: true`.

**On the web, the time is half a second off.** Web services tell the time in whole seconds. If you need more, [use your own endpoint](doc/servers.md#on-the-web).

**Which server has answered?** `AccurateTime.lastSyncDetails?.server`.

---

## 📟 Example App

The [example](example) is a race. Seven time servers run to answer, the fastest wins, and you find out if your device is late.

---

## 👤 Author & License

<a href="https://vdes.it">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://vdes.it/logo-dark.svg">
    <img src="https://vdes.it/logo-social.png" alt="VDES - Vincenzo De Simone" width="140">
  </picture>
</a>

Made and maintained by [Vincenzo De Simone (VDES)](https://vdes.it), who builds custom software, apps, e-commerce and automation for professionals and companies.

**Work with me**: [work@vdes.it](mailto:work@vdes.it) · [vdes.it](https://vdes.it) · [GitHub](https://github.com/enzo-desimone) · [LinkedIn](https://www.linkedin.com/in/enzo-desimone/) · [more Flutter packages](https://pub.dev/publishers/vdes.it/packages)

Contributions are welcome: start from the [contributing guide](CONTRIBUTING.md). Released under the [MIT License](LICENSE).
