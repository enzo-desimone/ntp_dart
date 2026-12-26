import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'race.dart';
import 'race_theme.dart';

/// What a server answered, and the code to have the same time in another app.
class ResultPanel extends StatelessWidget {
  const ResultPanel({
    required this.racers,
    required this.selected,
    required this.gutter,
    super.key,
  });

  final List<Racer> racers;
  final Racer? selected;
  final double gutter;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.inverseSurface,
    child: Padding(
      padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 24,
        children: [
          _Answer(racer: selected),
          _Code(code: _dart),
        ],
      ),
    ),
  );

  /// The fastest servers of the last race come first.
  String get _dart {
    if (kIsWeb) return 'final now = await AccurateTime.now();';
    final ranking = racers.ranking;
    // Until the end of the race, nobody knows who is the fastest.
    final [first, second, third, ...] = selected == null || ranking.length < 3
        ? startingLine
        : ranking;
    return '''
AccurateTime.configure(
  server: ${first.server},
  fallbackServers: [
    ${second.server},
    ${third.server},
  ],
);

final now = await AccurateTime.now();''';
  }
}

class _Answer extends StatelessWidget {
  const _Answer({required this.racer});

  final Racer? racer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onInverseSurface;
    final answer = racer?.answer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          answer == null ? 'The answers' : 'What ${racer!.name} answered',
          style: theme.textTheme.titleMedium?.copyWith(color: color),
        ),
        if (answer == null)
          Text(
            kIsWeb
                ? 'A browser cannot speak NTP, so on the web there is one '
                      'server, over HTTP. In the apps, seven of them race.'
                : 'After the race, select a server to read its answer.',
            style: theme.textTheme.bodyMedium?.copyWith(color: color),
          )
        else
          for (final (name, value, meaning) in [
            (
              'offset',
              '${answer.offset.inMicroseconds / 1000} ms',
              'The real time minus the time here',
            ),
            (
              'roundTripDelay',
              '${answer.roundTripDelay.inMicroseconds / 1000} ms',
              'From the question to the answer',
            ),
            (
              'stratum',
              '${answer.stratum}',
              answer.stratum == 0
                  ? 'It is not an NTP server'
                  : 'Steps from an atomic clock',
            ),
            (
              'referenceId',
              answer.referenceId ?? 'none',
              'Where this server gets the time',
            ),
          ])
            _Field(name: name, value: value, meaning: meaning),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.name,
    required this.value,
    required this.meaning,
  });

  final String name;
  final String value;
  final String meaning;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(name, style: _codeStyle(colors.inversePrimary)),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: _codeStyle(colors.onInverseSurface),
                ),
              ),
            ],
          ),
          Text(
            meaning,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onInverseSurface),
          ),
        ],
      ),
    );
  }
}

class _Code extends StatelessWidget {
  const _Code({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onInverseSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'The real time, in your app',
                style: theme.textTheme.titleMedium?.copyWith(color: color),
              ),
            ),
            _CopyButton(text: code, color: color),
          ],
        ),
        SelectableText(code, style: _codeStyle(color)),
      ],
    );
  }
}

TextStyle _codeStyle(Color color) => TextStyle(
  fontFamily: monospace,
  fontFeatures: noLigatures,
  fontWeight: FontWeight.w500,
  fontSize: 14,
  height: 1.55,
  color: color,
);

class _CopyButton extends StatefulWidget {
  const _CopyButton({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _isCopied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _isCopied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _isCopied = false);
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _copy,
    style: TextButton.styleFrom(
      foregroundColor: widget.color,
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    icon: Icon(_isCopied ? Icons.check : Icons.copy, size: 18),
    label: Text(_isCopied ? 'Copied' : 'Copy'),
  );
}
