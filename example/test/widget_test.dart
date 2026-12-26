import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ntp_dart/ntp_dart.dart';
import 'package:ntp_dart_example/main.dart';
import 'package:ntp_dart_example/src/race.dart';
import 'package:ntp_dart_example/src/words.dart';

/// How long each server takes, in milliseconds. Null: it does not answer.
const _network = <NtpServer, int?>{
  NtpServer.google: 18,
  NtpServer.cloudflare: 12,
  NtpServer.apple: 14,
  NtpServer.facebook: 21,
  NtpServer.microsoft: 33,
  NtpServer.nist: null,
  NtpServer.pool: 27,
};

/// The time servers of the tests.
class _FakeServers {
  _FakeServers(this.offset, [this.network = _network]);

  final Duration offset;
  final Map<NtpServer, int?> network;

  Future<NtpResponse> ask(NtpClient client) async {
    final server = NtpServer.values.singleWhere((s) => s.host == client.server);
    final delay = network[server];
    if (delay == null) throw const NtpTimeoutException('No answer');
    return NtpResponse(
      dateTime: DateTime.now().add(offset),
      offset: offset,
      roundTripDelay: Duration(milliseconds: delay),
      server: client.server,
      stratum: 3,
      referenceId: server.name,
    );
  }
}

class _FakeClient extends NtpClient {
  const _FakeClient(this.servers, {super.server});

  final _FakeServers servers;

  @override
  Future<NtpResponse> query({int samples = 1}) => servers.ask(this);
}

void main() {
  // By default, tests draw every letter as a wide square.
  setUpAll(() async {
    for (final (family, files) in const [
      ('Libre Franklin', ['LibreFranklin-Medium', 'LibreFranklin-ExtraBold']),
      ('JetBrains Mono', ['JetBrainsMono-Medium', 'JetBrainsMono-Bold']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('fonts/$file.ttf'));
      }
      await loader.load();
    }
  });

  tearDown(AccurateTime.debugReset);

  Future<void> open(
    WidgetTester tester,
    _FakeServers servers, {
    Size size = const Size(372, 900),
  }) async {
    AccurateTime.ntpClientFactory = ({
      server = '',
      port = 123,
      timeout = 5,
      isUtc = false,
    }) => _FakeClient(servers, server: server);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ExampleApp(ask: servers.ask));
  }

  /// The clock never stops, so pumpAndSettle would never end.
  Future<void> press(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pump();
    await tester.tap(find.text(label));
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the fastest server tells how late the phone is', (tester) async {
    await open(tester, _FakeServers(const Duration(milliseconds: 2318)));
    expect(find.text('on time?'), findsOneWidget);

    await press(tester, 'Start the race');
    expect(find.text('2.318 s late'), findsOneWidget);
    expect(find.text('What Cloudflare answered'), findsOneWidget);
    expect(find.text('12 ms'), findsOneWidget);
    expect(find.text('silent'), findsOneWidget);
    // The next requests of the app go to the winner.
    expect(find.textContaining('server: NtpServer.cloudflare'), findsOneWidget);
    expect(AccurateTime.isSynchronized, isTrue);
    expect(AccurateTime.lastSyncDetails?.server, NtpServer.cloudflare.host);

    await press(tester, 'Microsoft');
    expect(find.text('What Microsoft answered'), findsOneWidget);

    await press(tester, 'Run again');
    expect(find.text('What Cloudflare answered'), findsOneWidget);
  });

  testWidgets('a phone can also be ahead, or on time', (tester) async {
    await open(tester, _FakeServers(const Duration(minutes: -4, seconds: -10)));
    await press(tester, 'Start the race');
    expect(find.text('4 min 10 s ahead'), findsOneWidget);

    AccurateTime.clearCache();
    await tester.pumpWidget(const SizedBox());
    await open(tester, _FakeServers(const Duration(milliseconds: 20)));
    await press(tester, 'Start the race');
    expect(find.text('on time'), findsOneWidget);
  });

  testWidgets('notices when the user moves the clock', (tester) async {
    await open(tester, _FakeServers(Duration.zero));
    await press(tester, 'Start the race');
    expect(find.text('on time'), findsOneWidget);
    expect(find.textContaining('Now try to cheat'), findsOneWidget);

    // Five minutes back.
    AccurateTime.debugSetClocks(
      wallClock: () => DateTime.now().subtract(const Duration(minutes: 5)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.textContaining('You moved your clock'), findsOneWidget);
    expect(find.textContaining('back. The real time is'), findsOneWidget);
    expect(find.textContaining('s late'), findsOneWidget);
  });

  testWidgets('says when nobody answers', (tester) async {
    await open(tester, _FakeServers(Duration.zero, const {}));
    await press(tester, 'Start the race');
    expect(find.text('Nobody answered'), findsOneWidget);
    expect(find.text('silent'), findsNWidgets(startingLine.length));
    expect(find.text('Run again'), findsOneWidget);
  });

  test('describes how far a clock is', () {
    String late(Duration offset) => describeOffset(offset);
    expect(late(const Duration(milliseconds: 2318)), '2.318 s late');
    expect(late(const Duration(milliseconds: -640)), '0.640 s ahead');
    expect(late(const Duration(minutes: 4, seconds: 10)), '4 min 10 s late');
    expect(late(const Duration(hours: -3, minutes: -20)), '3 h 20 min ahead');
    expect(late(const Duration(days: 400)), '400 days late');
  });

  for (final (name, size, textScale) in const [
    ('a small phone', Size(280, 560), 1.0),
    ('a phone with large text', Size(360, 740), 2.0),
    ('a phone in landscape', Size(740, 360), 1.0),
    ('a large phone in landscape', Size(932, 430), 1.0),
    ('a tablet', Size(820, 1180), 1.0),
    ('a desktop', Size(1920, 1080), 1.0),
  ]) {
    testWidgets('fits $name', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      // Anything that overflows fails the test.
      await open(
        tester,
        _FakeServers(const Duration(minutes: 59, seconds: 59)),
        size: size,
      );
      await press(tester, 'Start the race');
      expect(find.text('59 min 59 s late'), findsOneWidget);
      await tester.ensureVisible(find.text('The real time, in your app'));
      await tester.pump();
    });
  }
}
