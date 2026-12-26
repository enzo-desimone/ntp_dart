import 'package:flutter/foundation.dart';
import 'package:ntp_dart/ntp_dart.dart';

/// Sends the question of [client], and waits for the answer.
typedef Ask = Future<NtpResponse> Function(NtpClient client);

/// A time server on the track, and what it answered.
class Racer {
  const Racer(this.name, {this.server, this.answer});

  final String name;

  /// Null on the web, where the time does not come from an NTP server.
  final NtpServer? server;

  /// Null before the race, and if the server did not answer.
  final NtpResponse? answer;
}

/// Who runs on this platform.
///
/// Browsers cannot speak NTP: there, the package reads the time from an HTTP
/// service of Cloudflare, so there is only one racer.
const List<Racer> startingLine = kIsWeb
    ? [Racer('Cloudflare')]
    : [
        Racer('Google', server: NtpServer.google),
        Racer('Cloudflare', server: NtpServer.cloudflare),
        Racer('Apple', server: NtpServer.apple),
        Racer('Facebook', server: NtpServer.facebook),
        Racer('Microsoft', server: NtpServer.microsoft),
        Racer('NIST', server: NtpServer.nist),
        Racer('NTP Pool', server: NtpServer.pool),
      ];

/// Asks everybody at the same time.
Future<List<Racer>> race(Ask ask) => Future.wait([
  for (final Racer(:name, :server) in startingLine) _run(name, server, ask),
]);

Future<Racer> _run(String name, NtpServer? server, Ask ask) async {
  final client = server == null
      ? const NtpClient(timeout: 3)
      : NtpClient(server: server.host, timeout: 3);
  try {
    return Racer(name, server: server, answer: await ask(client));
  } on NtpException {
    // No network, a network that blocks NTP, or a server that is too busy.
    return Racer(name, server: server);
  }
}

extension Podium on List<Racer> {
  /// Those who answered, from the fastest to the slowest.
  List<Racer> get ranking => where((racer) => racer.answer != null).toList()
    ..sort(
      (a, b) => a.answer!.roundTripDelay.compareTo(b.answer!.roundTripDelay),
    );
}
