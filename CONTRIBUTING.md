# 🤝 Contributing

Bugs, ideas and pull requests are welcome. For a big change, open an [issue](https://github.com/enzo-desimone/ntp_dart/issues) first, so we can talk about it.

## 🗂 Where things are

| Path                         | What is inside                                                          |
| ---------------------------- | ----------------------------------------------------------------------- |
| `lib/src/accurate_time.dart` | `AccurateTime`: the offset in memory, and the changes of the clock      |
| `lib/src/clients/`           | `NtpClient`: over UDP, and over HTTP for the web                        |
| `lib/src/protocol/`          | How to write a question and read an answer. It does not use the network |
| `lib/models/`                | The old paths, for who still imports them                               |
| `test/`                      | The tests, with clocks and servers that are not real                    |
| `example/`                   | The race                                                                |

## ✅ Before a pull request

```bash
dart format .
dart analyze
dart test
```

Then, in `example/`, `flutter analyze` and `flutter test`. If you fix a bug, add a test that fails without your fix. If you change how the package behaves, update the guides in `doc/` and the [changelog](CHANGELOG.md).
