import 'package:material_ui/material_ui.dart';

import 'headline.dart';
import 'race.dart';
import 'race_phase.dart';
import 'result_panel.dart';
import 'runner.dart';
import 'track.dart';
import 'words.dart';

/// The whole screen: how late the device is, the track, and the answers.
class RaceView extends StatelessWidget {
  const RaceView({
    required this.phase,
    required this.racers,
    required this.selected,
    required this.onSelected,
    required this.offset,
    required this.time,
    required this.clockChange,
    required this.onStart,
    super.key,
  });

  final RacePhase phase;
  final List<Racer> racers;
  final Racer? selected;
  final ValueChanged<Racer> onSelected;

  /// The real time minus the time of the device, once it is known.
  final Duration? offset;

  /// The real time, once it is known.
  final DateTime? time;

  /// How much the user has moved the clock of the device, if they have.
  final Duration? clockChange;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LayoutBuilder(
      builder: (context, constraints) {
        final window = constraints.biggest;
        final isWide = window.width >= 900;
        final gutter = isWide ? (window.width * 0.04).clamp(32.0, 64.0) : 16.0;
        final device = deviceName(window);
        // The device has a lane that is almost twice as high.
        final lanes = racers.length + 2.3;
        final race = [
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, isWide ? 32 : 14, gutter, 0),
            child: Headline(
              phase: phase,
              offset: offset,
              time: time,
              device: device,
              isWide: isWide,
            ),
          ),
          Track(
            phase: phase,
            racers: racers,
            selected: selected,
            onSelected: onSelected,
            mood: _mood,
            time: time,
            device: device,
            laneHeight: ((window.height - (isWide ? 350 : 280)) / lanes).clamp(
              42,
              racers.length == 1 ? 150 : 76,
            ),
            gutter: gutter,
            isWide: isWide,
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 16, gutter, isWide ? 28 : 20),
            child: _Controls(
              phase: phase,
              hasTime: time != null,
              clockChange: clockChange,
              isWide: isWide,
              onStart: onStart,
            ),
          ),
        ];

        if (!isWide) {
          return SafeArea(
            // Unlike a ListView, it keeps the track when it is out of sight.
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...race,
                  ResultPanel(
                    racers: racers,
                    selected: selected,
                    gutter: gutter,
                  ),
                ],
              ),
            ),
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SafeArea(
                right: false,
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: race,
                    ),
                  ),
                ),
              ),
            ),
            ColoredBox(
              color: Theme.of(context).colorScheme.inverseSurface,
              child: SizedBox(
                width: (window.width * 0.32).clamp(360, 520),
                child: SafeArea(
                  left: false,
                  child: SingleChildScrollView(
                    child: ResultPanel(
                      racers: racers,
                      selected: selected,
                      gutter: 28,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Mood get _mood => switch (offset) {
    final offset? when phase.index >= RacePhase.running.index =>
      offset.abs() < tolerance
          ? Mood.onTime
          : offset.isNegative
          ? Mood.ahead
          : Mood.late,
    _ => Mood.waiting,
  };
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.phase,
    required this.hasTime,
    required this.clockChange,
    required this.isWide,
    required this.onStart,
  });

  final RacePhase phase;
  final bool hasTime;
  final Duration? clockChange;
  final bool isWide;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final button = FilledButton(
      onPressed: phase.isBusy ? null : onStart,
      style: FilledButton.styleFrom(
        minimumSize: const Size(220, 58),
        textStyle: text.titleLarge,
      ),
      child: Text(switch (phase) {
        RacePhase.ready => 'Start the race',
        RacePhase.onYourMarks || RacePhase.running => 'Running',
        RacePhase.finished => 'Run again',
      }),
    );
    final hint = Semantics(
      liveRegion: true,
      child: Text(switch (clockChange) {
        _ when phase != RacePhase.finished || !hasTime => '',
        null =>
          'Now try to cheat: change the time in the settings, then come '
              'back. The real time stays right.',
        final change =>
          'You moved your clock ${describeAmount(change)} '
              '${change.isNegative ? 'back' : 'forward'}. The real time is '
              'still right.',
      }, style: text.bodyMedium),
    );
    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [button, hint],
      );
    }
    return Row(
      spacing: 28,
      children: [
        button,
        Expanded(child: hint),
      ],
    );
  }
}
