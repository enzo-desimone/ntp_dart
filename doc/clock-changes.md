# 🕵️ Clock changes

Anybody can open the settings of their phone and choose another time. `AccurateTime` notices it, because it also counts the time with a second clock that nobody can move: the one that measures how long the app has been running.

- [What is noticed, and when](#what-is-noticed-and-when)
- [Why forward is different](#why-forward-is-different)
- [Protect a reward, or a trial](#protect-a-reward-or-a-trial)
- [What it cannot stop](#what-it-cannot-stop)

---

## What is noticed, and when

```dart
AccurateTime.onClockTampered.listen((change) {
  final direction = change.isNegative ? 'back' : 'forward';
  print('Somebody moved the clock $direction by ${change.abs()}');
});
```

| What happens            | The time you read                       | `isSynchronized`             | `isTampered`                | `onClockTampered`                   |
| ----------------------- | --------------------------------------- | ---------------------------- | --------------------------- | ----------------------------------- |
| The clock moves **back** | Stays right, also offline              | `true`                       | `true`, until the next answer | At the next read                  |
| The clock moves **forward** | Right again after the next answer   | `false`, until the next answer | `false`                   | After the next answer               |
| The device **sleeps**   | Stays right                             | `false`, until the next answer | `false`                   | Nothing                             |

Every change is reported once, with how much the clock moved. "The next answer" is the next request to a server that succeeds: any read starts one by itself.

Changes below 2 seconds are ignored, because devices adjust their own clock all the time. The limit grows a little with the time since the last answer: 0.05% of it, or 1.8 seconds every hour.

---

## Why forward is different

On many devices, such as Android phones, the second clock stops during a sleep. So these two stories look the same from inside the app:

- the user moved the clock one hour forward;
- the phone slept for one hour.

Only a server can tell. Until it answers, `isSynchronized` is `false`, and the time you read is the clock of the device plus the old offset: if the user is offline, that can be a **wrong time**.

If this matters, do not accept it:

```dart
final now = await AccurateTime.now(allowFallback: false);
```

It asks a server when there is a doubt, and throws an `NtpException` if nobody answers.

---

## Protect a reward, or a trial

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

Three things to remember:

- Save `lastGift` from `AccurateTime` too, never from `DateTime.now()`.
- Do not use `nowSync()` for this: when it has a doubt, it answers anyway.
- After `restoreCache()`, `isSynchronized` is `false`: a saved offset is not enough for a gift.

---

## What it cannot stop

NTP packets are not signed. The package refuses the answers that do not match its question, and those from another address, but whoever controls the network of the user can still give them a false time.

And an app on a phone can be modified. This is fine for a daily gift or a countdown. For anything worth real money, check the time on your server.
