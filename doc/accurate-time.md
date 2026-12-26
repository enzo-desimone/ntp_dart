# ⚡ AccurateTime

`AccurateTime` asks a server once, and remembers the **offset**: how far the clock of the device is from the real time. Every later read is the clock of the device plus that offset, so it needs no network.

- [Ways to read the time](#ways-to-read-the-time)
- [Settings](#settings)
- [When it uses the network](#when-it-uses-the-network)
- [When no server answers](#when-no-server-answers)
- [Offline start](#offline-start)
- [State](#state)
- [In your tests](#in-your-tests)

---

## Ways to read the time

| Method                | Gives you                                                                                 |
| --------------------- | ----------------------------------------------------------------------------------------- |
| `now()`               | The time. It waits for a server only if it has to                                         |
| `nowSync()`           | The time, at once. If it needs a server, it asks in the background                        |
| `stream()`            | The time every second, or every `interval`                                                |
| `nowToIsoString()`    | The time as text, such as `2026-12-26T09:30:00.000Z`. It is in UTC, unless you pass `isUtc: false` |
| `query()`             | The time and the details of the last answer: see [NtpResponse](servers.md#the-answer). It throws if it needs a server and nobody answers |

All of them take `isUtc`. By default the time is in the time zone of the user.

```dart
final now = await AccurateTime.now();
final utc = AccurateTime.nowSync(isUtc: true);
final text = await AccurateTime.nowToIsoString();

final subscription = AccurateTime.stream(
  interval: const Duration(milliseconds: 100),
).listen((time) => print(time));
```

`now()`, `query()` and `nowToIsoString()` also take `forceRefresh: true`, to ask a server even if the time in memory is still good.

---

## Settings

Set them once, before the first read. What you leave out keeps its value:

```dart
AccurateTime.configure(
  server: NtpServer.cloudflare,
  fallbackServers: [NtpServer.google, NtpServer.apple],
  customFallbackServers: ['ntp.example.com'],
  samples: 3,
  timeout: 4,
  syncInterval: const Duration(minutes: 15),
  retryCooldown: const Duration(seconds: 30),
);
```

| Option                  | What it does                                                                     | Default            |
| ----------------------- | -------------------------------------------------------------------------------- | ------------------ |
| `server`                | The first server to ask                                                          | `NtpServer.google` |
| `customServer`          | The same, for a server that is not in `NtpServer`: a name or an IP address       |                    |
| `fallbackServers`       | Who to ask if it does not answer, in this order                                  | Nobody             |
| `customFallbackServers` | The same, for other servers. They come after `fallbackServers`                   | Nobody             |
| `port`                  | The UDP port                                                                     | `123`              |
| `timeout`               | How many seconds to wait for each answer                                         | `5`                |
| `samples`               | How many times to ask. It keeps the fastest answer, which is the most precise    | `1`                |
| `syncInterval`          | How long an answer is good for                                                   | 60 minutes         |
| `retryCooldown`         | How long to wait after a failure, before asking again                            | 15 seconds         |
| `apiUrl`                | Only on the web: [the address to ask](servers.md#on-the-web)                     | Cloudflare         |
| `parseResponse`         | Only on the web: how to read what `apiUrl` answers                               | Automatic          |

The methods that read the time also take `server`, `customServer`, `fallbackServers`, `port`, `timeout` and `samples`, for that call only.

> [!NOTE]
> There is one time in memory, and it is good for every server. If it is still fresh, `now(server: NtpServer.apple)` does not ask Apple: add `forceRefresh: true` for that.

---

## When it uses the network

A server is asked:

- the first time;
- when the last answer is older than `syncInterval`;
- when the clock of the device [does something strange](clock-changes.md);
- when you pass `forceRefresh: true`.

If several calls need an answer at the same moment, they share one request. With `samples: 3` there are three small packets, 48 bytes each.

---

## When no server answers

By default you still get a time: the clock of the device, plus the last known offset if there is one. If you prefer an error, pass `allowFallback: false`:

```dart
try {
  final now = await AccurateTime.now(allowFallback: false);
  print('This comes from a server: $now');
} on NtpException catch (e) {
  print('No time, because ${e.message}');
}
```

You can also look before you trust a value:

```dart
if (AccurateTime.isSynchronized) {
  // Checked with a server, not too long ago, and nobody touched the clock.
}
```

After a failure, the network is left alone for `retryCooldown`. In the meantime, `now(allowFallback: false)` throws at once, and the `cause` of the error is the last failure. `nowSync()` never throws: look at `AccurateTime.lastFailedAttempt`.

---

## Offline start

The offset only lives in memory. To have the right time from the first frame, save it and give it back:

```dart
// After a successful request, for example with shared_preferences.
if (AccurateTime.isSynchronized) {
  await prefs.setInt('offset', AccurateTime.cachedOffset!.inMicroseconds);
}

// When the app starts, before anything else.
if (prefs.getInt('offset') case final saved?) {
  AccurateTime.restoreCache(offset: Duration(microseconds: saved));
}
```

A saved offset is used at once, but not trusted: somebody may have changed the clock while the app was closed. So `isSynchronized` stays `false`, and the first read still asks a server. If you are offline, the saved offset stays in use.

`restoreCache()` also takes `syncTime`, the moment you measured the offset. It only comes back from `lastSyncTime`.

---

## State

| Property            | Type           | What it tells                                                            |
| ------------------- | -------------- | ------------------------------------------------------------------------ |
| `isSynchronized`    | `bool`         | The time comes from a server, it is fresh, and the clock was not touched |
| `cachedOffset`      | `Duration?`    | The real time minus the time of the device. `null` until it is known     |
| `lastSyncDetails`   | `NtpResponse?` | [The last answer](servers.md#the-answer), with the server that gave it   |
| `lastSyncTime`      | `DateTime?`    | When it arrived, on the clock of the device                              |
| `lastFailedAttempt` | `DateTime?`    | When nobody answered, on the clock of the device                         |
| `isTampered`        | `bool`         | [The clock was moved back](clock-changes.md) since the last answer       |
| `onClockTampered`   | `Stream<Duration>` | [Every change of the clock](clock-changes.md)                        |
| `syncInterval`      | `Duration`     | The setting. You can also change it here, or with `setSyncInterval()`    |
| `retryCooldown`     | `Duration`     | The setting. You can also change it here, or with `setRetryCooldown()`   |

`AccurateTime.clearCache()` forgets the offset, the last answer and the last failure, and ignores the requests that are still on their way. The settings stay.

---

## In your tests

Tests should not use the network. Give `AccurateTime` a client that answers what you want:

```dart
class FakeClient extends NtpClient {
  const FakeClient(this.offset);

  /// How late the device is.
  final Duration offset;

  @override
  Future<NtpResponse> query({int samples = 1}) async => NtpResponse(
    dateTime: DateTime.now().add(offset),
    offset: offset,
    roundTripDelay: const Duration(milliseconds: 12),
    server: 'test',
  );
}

void main() {
  tearDown(AccurateTime.debugReset);

  test('the device is two hours late', () async {
    AccurateTime.ntpClientFactory =
        ({server = '', port = 123, timeout = 5, isUtc = false}) =>
            const FakeClient(Duration(hours: 2));

    final now = await AccurateTime.now();
    expect(now.difference(DateTime.now()).inMinutes, closeTo(120, 1));
  });
}
```

To test what happens when the user changes the time, replace the clock too:

```dart
AccurateTime.debugSetClocks(
  wallClock: () => DateTime.now().subtract(const Duration(minutes: 5)),
);
```

`debugReset()` puts everything back.
