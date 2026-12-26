# 🏁 ntp_dart example

A race. Seven time servers get the same question at the same moment, and the first to answer wins. Then you find out if your device is on time.

<p align="center">
  <img src="example.webp" alt="The example on a desktop and on a phone: Cloudflare wins in 12 milliseconds, and the device is 2.318 seconds late" width="820" />
</p>

---

## 🚀 Run it

You need Flutter 3.47 or later.

```bash
flutter run
```

There is nothing to set up. It runs on Android, iOS, macOS, Windows, Linux and the web, in every window size.

On the web there is one server only: a browser cannot speak NTP, so it asks Cloudflare over HTTP.

---

## 🏃 What to try

1. Start the race. The answers are real: the slow motion only makes them visible.
2. Select a server to read what it answered.
3. **Try to cheat**: change the time in the settings of your device, and come back. The race knows how much you moved it, and the real time stays right.
4. Go offline, and run again. Nobody wins.
5. Copy the code. The fastest servers of your race are already in it.

---

## 🗂 Where to look

| File                                             | What it shows                                                       |
| ------------------------------------------------ | ------------------------------------------------------------------- |
| [`lib/main.dart`](lib/main.dart)                 | `AccurateTime`: the settings, the live clock, the changes           |
| [`lib/src/race.dart`](lib/src/race.dart)         | `NtpClient`: many servers at the same time, and those who are silent |
| [`lib/src/runner.dart`](lib/src/runner.dart)     | How to draw somebody who runs                                       |
| [`test/widget_test.dart`](test/widget_test.dart) | How to test an app without a network, and with another time         |
| [`bin/console.dart`](bin/console.dart)           | The whole package without Flutter: `dart run bin/console.dart`      |
