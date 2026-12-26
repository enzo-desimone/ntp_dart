# 🎯 Servers and the web

- [The servers](#the-servers)
- [Ask one yourself](#ask-one-yourself)
- [The answer](#the-answer)
- [The errors](#the-errors)
- [On the web](#on-the-web)
- [How it stays safe](#how-it-stays-safe)

---

## The servers

| `NtpServer`   | `host`                | Who runs it                                |
| ------------- | --------------------- | ------------------------------------------ |
| `google`      | `time.google.com`     | Google. `AccurateTime` uses it by default  |
| `cloudflare`  | `time.cloudflare.com` | Cloudflare                                 |
| `facebook`    | `time.facebook.com`   | Meta                                       |
| `microsoft`   | `time.windows.com`    | Microsoft                                  |
| `apple`       | `time.apple.com`      | Apple                                      |
| `nist`        | `time.nist.gov`       | The American institute of standards        |
| `pool`        | `pool.ntp.org`        | Volunteers. `NtpClient` uses it by default |

They are all free. Use them with respect: `AccurateTime` already does, with one request per hour. NIST wants at least 4 seconds between two requests, so do not use it with `samples`.

To find out which one is the fastest where you are, run [the example](../example).

---

## Ask one yourself

`NtpClient` sends a question to one server, and remembers nothing:

```dart
final client = NtpClient(
  server: 'ntp.example.com', // Or NtpServer.apple.host.
  timeout: 3,
);

final now = await client.now(); // Only the time.
final answer = await client.query(samples: 3); // Everything.
```

| Option          | What it does                                           | Default          |
| --------------- | ------------------------------------------------------ | ---------------- |
| `server`        | A name or an IP address                                | `'pool.ntp.org'` |
| `port`          | The UDP port                                           | `123`            |
| `timeout`       | How many seconds to wait for each answer               | `5`              |
| `isUtc`         | The time in UTC, instead of the time zone of the user  | `false`          |
| `apiUrl`        | Only on the web: [the address to ask](#on-the-web)     | Cloudflare       |
| `parseResponse` | Only on the web: how to read what `apiUrl` answers     | Automatic        |

With `samples: 3` it asks three times, one after the other, and keeps the fastest answer: the less a packet travels, the less it can be wrong. It stops at the first failure, so a silent server costs one `timeout`, not three.

`client.endpoint` is what it really asks: `host:port`, or the web address.

---

## The answer

`query()` returns an `NtpResponse`, both from `NtpClient` and from `AccurateTime`:

| Field            | Type       | What it is                                                                      |
| ---------------- | ---------- | ------------------------------------------------------------------------------- |
| `dateTime`       | `DateTime` | The real time, already corrected for the time the answer took                   |
| `offset`         | `Duration` | The real time minus the time of the device. Positive: the device is late        |
| `roundTripDelay` | `Duration` | How long the packet travelled, there and back                                   |
| `server`         | `String`   | Who answered                                                                    |
| `stratum`        | `int`      | Steps from an atomic clock or a GPS: `1` is the closest. `0`: not an NTP server  |
| `referenceId`    | `String?`  | Where that server gets the time, such as `GPS`, `GOOG` or an IP address         |
| `leapIndicator`  | `int`      | `1` or `2`: the last minute of the day has a second more, or a second less      |
| `rootDelay`      | `Duration` | How far that server is from its atomic clock, there and back                    |
| `rootDispersion` | `Duration` | How wrong that server can be, at most                                           |

Two answers with the same values are equal, and `copyWith()` changes some of them. On the web `referenceId` is `WEB`, and after `restoreCache()` it is `CACH`: in both cases there is no NTP server, so the last fields are empty.

---

## The errors

They are all `NtpException`, with a `message` and the `cause`, if there is one:

```dart
try {
  final answer = await NtpClient().query();
  print(answer.dateTime);
} on NtpTimeoutException catch (e) {
  print('No answer in ${e.duration}');
} on NtpKissOfDeathException catch (e) {
  print('The server does not want us: ${e.code}');
} on NtpException catch (e) {
  print('${e.message}, because of ${e.cause}');
}
```

| Error                      | When                                                                                       |
| -------------------------- | ------------------------------------------------------------------------------------------ |
| `NtpTimeoutException`      | No answer within `timeout`. It is also a `TimeoutException`                                |
| `NtpKissOfDeathException`  | The server refuses. The `code` says why: `RATE` is too many requests, `DENY` and `RSTR` mean do not come back |
| `NtpException`             | Everything else: no network, unknown server, an answer that makes no sense                 |

`AccurateTime.now()` hides them, unless you pass [`allowFallback: false`](accurate-time.md#when-no-server-answers).

---

## On the web

A browser cannot send NTP packets. So on the web, the package asks an HTTP address: by default `https://www.cloudflare.com/cdn-cgi/trace`. `server`, `fallbackServers` and `port` do nothing there.

Cloudflare tells the time in whole seconds. The package assumes the middle of that second, so the error is at most about half a second. For more precision, use an address of yours that also sends the milliseconds:

```dart
AccurateTime.configure(apiUrl: 'https://api.example.com/time');
```

It can answer with any of these:

| Format                                       | Example                         |
| -------------------------------------------- | ------------------------------- |
| ISO 8601. Without a time zone, it is UTC     | `2026-10-14T08:00:00.500Z`      |
| Unix time, in seconds or milliseconds        | `1791964800`, `1791964800500`   |
| HTTP date                                    | `Wed, 14 Oct 2026 08:00:00 GMT` |
| Cloudflare trace                             | `ts=1791964800.123`             |

If the body is something else, it reads the `Date` header. For JSON, or anything else, tell it how:

```dart
AccurateTime.configure(
  apiUrl: 'https://api.example.com/time',
  parseResponse: (response) {
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    return DateTime.parse(json['utc'] as String);
  },
);
```

`NtpClient` takes the same two options. On the other platforms they do nothing, so the same code works everywhere.

> [!WARNING]
> If the address is on another domain, it must allow [CORS](https://developer.mozilla.org/docs/Web/HTTP/CORS), or the browser hides the answer. The `Date` header also needs `Access-Control-Expose-Headers: Date`.

---

## How it stays safe

- Every question carries a random number of 64 bits, and an answer without it is ignored. It does not reveal the time of the device either.
- Only the server that was asked can answer, from the same address and port.
- Servers that say they are not synchronized are refused.
- It works after 2036, when the counter of NTP starts again from zero.
- If a network cannot reach the IPv4 address of a server, it tries the IPv6 one.

What it cannot do is in [the guide to clock changes](clock-changes.md#what-it-cannot-stop).
