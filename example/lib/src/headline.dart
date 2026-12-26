import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'race_phase.dart';
import 'race_theme.dart';
import 'words.dart';

/// How late the device is, in large letters.
class Headline extends StatelessWidget {
  const Headline({
    required this.phase,
    required this.offset,
    required this.time,
    required this.device,
    required this.isWide,
    super.key,
  });

  final RacePhase phase;

  /// The real time minus the time of the device. Null if nobody answered.
  final Duration? offset;

  /// The real time. Null until somebody has won.
  final DateTime? time;
  final String device;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final body = isWide ? text.bodyLarge : text.bodyMedium;
    final (before, title, after) = _words;
    return ConstrainedBox(
      // The track must not move while the words change.
      constraints: BoxConstraints(
        minHeight: MediaQuery.textScalerOf(context).scale(isWide ? 196 : 146),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: isWide ? 8 : 4,
        children: [
          Semantics(
            liveRegion: true,
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(before, style: body),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    title,
                    maxLines: 1,
                    style: text.displayLarge?.copyWith(
                      fontSize: isWide ? 84 : 48,
                      letterSpacing: isWide ? -3.4 : -1.8,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (time case final time? when phase == RacePhase.finished)
            Wrap(
              spacing: isWide ? 40 : 24,
              runSpacing: 4,
              children: [
                _Clock(label: 'Real time', time: time),
                _Clock(label: 'Your $device', time: time.subtract(offset!)),
              ],
            )
          else
            Text(after, style: body),
        ],
      ),
    );
  }

  (String, String, String) get _words => switch (phase) {
    RacePhase.ready => (
      'Is your $device',
      'on time?',
      kIsWeb
          ? 'Ask the network for the real time, and find out.'
          : 'Seven time servers race to answer. The first one tells you.',
    ),
    RacePhase.onYourMarks => (
      'Asking for the time',
      'Ready, set',
      kIsWeb
          ? 'The server is about to answer.'
          : 'All the servers get the question at the same moment.',
    ),
    RacePhase.running => (
      'In slow motion',
      'Go!',
      'In reality, it was over in the blink of an eye.',
    ),
    RacePhase.finished => switch (offset) {
      null => (
        'No winner',
        'Nobody answered',
        kIsWeb
            ? 'You are offline, or something blocks cloudflare.com.'
            : 'You are offline, or this network blocks NTP (UDP port 123).',
      ),
      final offset when offset.abs() < tolerance => (
        'Your $device is',
        'on time',
        '',
      ),
      final offset => ('Your $device is', describeOffset(offset), ''),
    },
  };
}

class _Clock extends StatelessWidget {
  const _Clock({required this.label, required this.time});

  final String label;
  final DateTime time;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodyMedium),
        Text(
          describeTime(time),
          style: TextStyle(
            fontFamily: monospace,
            fontFeatures: noLigatures,
            fontWeight: FontWeight.w700,
            fontSize: 20,
            height: 1.2,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    ),
  );
}
