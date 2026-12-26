import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ntp_dart/ntp_dart.dart';

import 'src/race.dart';
import 'src/race_phase.dart';
import 'src/race_theme.dart';
import 'src/race_view.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({this.ask = _ask, super.key});

  /// Replaced in the tests, which have no network.
  final Ask ask;

  /// On the web, the first request also opens the connection: it is slow, and
  /// the package keeps the fastest of the three.
  static Future<NtpResponse> _ask(NtpClient client) =>
      client.query(samples: kIsWeb ? 3 : 1);

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'NTP Dart',
    debugShowCheckedModeBanner: false,
    theme: raceTheme(Brightness.light),
    darkTheme: raceTheme(Brightness.dark),
    home: RacePage(ask: ask),
  );
}

/// Finds the fastest server with [NtpClient], then keeps the real time with
/// [AccurateTime].
///
/// Most apps only need `await AccurateTime.now()`: the race is a way to see
/// what happens inside.
class RacePage extends StatefulWidget {
  const RacePage({required this.ask, super.key});

  final Ask ask;

  @override
  State<RacePage> createState() => _RacePageState();
}

class _RacePageState extends State<RacePage> {
  RacePhase _phase = RacePhase.ready;
  List<Racer> _racers = startingLine;
  Racer? _selected;

  /// The real time. Null until somebody has won.
  DateTime? _time;
  Timer? _ticks;

  /// How much the user has moved the clock of the device.
  Duration? _clockChange;
  late final StreamSubscription<Duration> _clockChanges;

  @override
  void initState() {
    super.initState();
    _clockChanges = AccurateTime.onClockTampered.listen(
      (change) => setState(() => _clockChange = change),
    );
  }

  @override
  void dispose() {
    unawaited(_clockChanges.cancel());
    _ticks?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _phase = RacePhase.onYourMarks;
      _racers = startingLine;
      _selected = null;
      _clockChange = null;
    });
    final (racers, _) = await (
      race(widget.ask),
      Future<void>.delayed(marksDuration),
    ).wait;
    if (!mounted) return;

    setState(() {
      _racers = racers;
      _phase = RacePhase.running;
    });
    await Future<void>.delayed(runDuration);
    if (!mounted) return;

    final ranking = racers.ranking;
    if (ranking.isNotEmpty) _useTheFastest(ranking);
    setState(() {
      _phase = RacePhase.finished;
      _selected = ranking.firstOrNull;
    });
  }

  void _useTheFastest(List<Racer> ranking) {
    AccurateTime.configure(
      server: ranking.first.server,
      fallbackServers: [for (final racer in ranking.skip(1)) ?racer.server],
    );
    if (!AccurateTime.isSynchronized) {
      // The answer of the winner is good from now on. AccurateTime confirms it
      // by itself, in the background.
      AccurateTime.restoreCache(offset: ranking.first.answer!.offset);
    }
    _time = AccurateTime.nowSync();
    _ticks ??= Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => setState(() => _time = AccurateTime.nowSync()),
    );
  }

  /// The real time minus the time of the device.
  Duration? get _offset {
    final winner = _racers.ranking.firstOrNull;
    if (winner == null) return null;
    // It changes by itself when the user moves the clock of the device.
    return AccurateTime.cachedOffset ?? winner.answer!.offset;
  }

  @override
  Widget build(BuildContext context) => RaceView(
    phase: _phase,
    racers: _racers,
    selected: _selected,
    onSelected: (racer) => setState(() => _selected = racer),
    offset: _offset,
    time: _offset == null ? null : _time,
    clockChange: _clockChange,
    onStart: _start,
  );
}
