import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'race.dart';
import 'race_phase.dart';
import 'race_theme.dart';
import 'runner.dart';
import 'words.dart';

/// One lane for each server, and a wider one in front for the device.
class Track extends StatefulWidget {
  const Track({
    required this.phase,
    required this.racers,
    required this.selected,
    required this.onSelected,
    required this.mood,
    required this.time,
    required this.device,
    required this.laneHeight,
    required this.gutter,
    required this.isWide,
    super.key,
  });

  final RacePhase phase;
  final List<Racer> racers;
  final Racer? selected;
  final ValueChanged<Racer> onSelected;
  final Mood mood;

  /// What the clocks show. Null until somebody has won.
  final DateTime? time;

  /// "phone", "tablet" or "computer".
  final String device;
  final double laneHeight;

  /// The space between the names and the edge of the screen.
  final double gutter;
  final bool isWide;

  @override
  State<Track> createState() => _TrackState();
}

/// How much of a runner is over the lane above, as a part of a lane.
const _overlap = 0.28;

class _TrackState extends State<Track> with TickerProviderStateMixin {
  /// 0: everybody is on the starting line. 1: the winner is on the other one.
  late final _run = AnimationController(vsync: this, duration: runDuration);

  /// The steps on the spot, while the servers are answering.
  late final _warmUp = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 640),
  );

  @override
  void didUpdateWidget(Track old) {
    super.didUpdateWidget(old);
    if (old.phase == widget.phase) return;
    final isStill = MediaQuery.disableAnimationsOf(context);
    switch (widget.phase) {
      case RacePhase.ready:
        _run.value = 0;
      case RacePhase.onYourMarks:
        _run.value = 0;
        if (!isStill) _warmUp.repeat();
      case RacePhase.running:
        _warmUp.reset();
        if (!isStill) _run.forward();
      case RacePhase.finished:
        _run.value = 1;
    }
  }

  @override
  void dispose() {
    _run.dispose();
    _warmUp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isFinished = widget.phase == RacePhase.finished;
    final ranking = widget.racers.ranking;
    final winner = isFinished ? ranking.firstOrNull : null;
    final nameWidth = widget.gutter + (widget.isWide ? 116 : 78);
    final resultWidth = widget.isWide ? 104.0 : 66.0;
    final deviceLane = kIsWeb ? widget.laneHeight : widget.laneHeight * 1.8;

    return Stack(
      children: [
        Padding(
          // The heads go beyond the lanes.
          padding: EdgeInsets.only(top: widget.laneHeight * _overlap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final racer in widget.racers)
                _Lane(
                  height: widget.laneHeight,
                  name: racer.name,
                  gutter: widget.gutter,
                  nameWidth: nameWidth,
                  result: !isFinished
                      ? ''
                      : switch (racer.answer) {
                          final answer? => describeDelay(answer.roundTripDelay),
                          null => 'silent',
                        },
                  resultWidth: resultWidth,
                  isWinner: racer == winner,
                  isSelected: racer == widget.selected,
                  onPressed: isFinished && racer.answer != null
                      ? () => widget.onSelected(racer)
                      : null,
                ),
              _Lane(
                height: deviceLane,
                name: 'Your ${widget.device}',
                gutter: widget.gutter,
                nameWidth: nameWidth,
                resultWidth: resultWidth,
              ),
            ],
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRect(
              child: CustomPaint(
                painter: _RunnersPainter(
                  run: _run,
                  warmUp: _warmUp,
                  phase: widget.phase,
                  racers: widget.racers,
                  fastest: ranking.firstOrNull,
                  mood: widget.mood,
                  hour: widget.time?.hour ?? 10,
                  minute: widget.time?.minute ?? 0,
                  laneHeight: widget.laneHeight,
                  deviceLane: deviceLane,
                  // The foot behind must not cover the names.
                  start:
                      nameWidth +
                      max(widget.isWide ? 44 : 22, deviceLane * 0.31),
                  // Nor the hand in front the results.
                  end:
                      resultWidth +
                      max(widget.isWide ? 34 : 26, widget.laneHeight * 0.32),
                  colors: colors,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Lane extends StatelessWidget {
  const _Lane({
    required this.height,
    required this.name,
    required this.gutter,
    required this.nameWidth,
    required this.resultWidth,
    this.result = '',
    this.isWinner = false,
    this.isSelected = false,
    this.onPressed,
  });

  final double height;
  final String name;
  final double gutter;
  final double nameWidth;
  final double resultWidth;
  final String result;
  final bool isWinner;
  final bool isSelected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = isWinner ? colors.onSecondaryContainer : colors.onSurface;
    final isStrong = isWinner || isSelected;
    Widget cell(double width, Alignment alignment, Text text) => SizedBox(
      width: width,
      child: Align(
        alignment: alignment,
        child: FittedBox(fit: BoxFit.scaleDown, child: text),
      ),
    );

    return Semantics(
      selected: onPressed == null ? null : isSelected,
      child: Material(
        color: isWinner ? colors.secondaryContainer : Colors.transparent,
        shape: Border(top: BorderSide(color: colors.outlineVariant, width: 3)),
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: EdgeInsets.only(left: gutter, right: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  cell(
                    nameWidth - gutter,
                    Alignment.centerLeft,
                    Text(
                      name,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: color,
                        fontWeight: isStrong ? FontWeight.w800 : null,
                      ),
                    ),
                  ),
                  cell(
                    resultWidth - 12,
                    Alignment.centerRight,
                    Text(
                      result,
                      style: TextStyle(
                        fontFamily: monospace,
                        fontFeatures: noLigatures,
                        fontWeight: isStrong
                            ? FontWeight.w700
                            : FontWeight.w500,
                        fontSize: 15,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RunnersPainter extends CustomPainter {
  _RunnersPainter({
    required this.run,
    required this.warmUp,
    required this.phase,
    required this.racers,
    required this.fastest,
    required this.mood,
    required this.hour,
    required this.minute,
    required this.laneHeight,
    required this.deviceLane,
    required this.start,
    required this.end,
    required this.colors,
  }) : super(repaint: Listenable.merge([run, warmUp]));

  final Animation<double> run;
  final Animation<double> warmUp;
  final RacePhase phase;
  final List<Racer> racers;
  final Racer? fastest;
  final Mood mood;
  final int hour;
  final int minute;
  final double laneHeight;
  final double deviceLane;

  /// The starting line, from the left.
  final double start;

  /// The finishing line, from the right.
  final double end;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final top = laneHeight * _overlap;
    final finish = size.width - end;
    _drawLines(canvas, top, finish, size.height);

    for (final (index, racer) in racers.indexed) {
      final best = fastest?.answer?.roundTripDelay.inMicroseconds;
      final delay = racer.answer?.roundTripDelay.inMicroseconds;
      final isWinner = phase == RacePhase.finished && racer == fastest;
      _drawRunner(
        canvas,
        ground: top + laneHeight * (index + 1),
        // With only one of them, there is room for all of the runner.
        scale: laneHeight / (racers.length == 1 ? 156 : 122),
        finish: finish,
        // Twice the time, half of the way.
        body: isWinner ? colors.onSecondaryContainer : colors.onSurface,
        distance: best == null || delay == null
            ? 0
            : (best / delay).clamp(0.2, 1),
        drawHead: (runner) => runner.clockHead(
          face: isWinner ? colors.secondaryContainer : colors.tertiaryContainer,
          hands: colors.onTertiaryContainer,
          hour: hour,
          minute: minute,
        ),
      );
    }

    _drawRunner(
      canvas,
      ground: top + laneHeight * racers.length + deviceLane,
      scale: deviceLane / 156,
      finish: finish,
      body: colors.onSurface,
      isTired: mood == Mood.late,
      distance: switch (mood) {
        Mood.waiting => 0,
        Mood.late => 0.1,
        Mood.onTime => 0.94,
        // It did not wait for the start.
        Mood.ahead => 1.16,
      },
      drawHead: (runner) => runner.phoneHead(
        screen: mood == Mood.late || mood == Mood.ahead
            ? colors.errorContainer
            : colors.tertiaryContainer,
        face: colors.onErrorContainer,
        mood: mood,
      ),
    );
  }

  void _drawLines(Canvas canvas, double top, double finish, double bottom) {
    canvas.drawRect(
      Rect.fromLTRB(start - 1.5, top, start + 1.5, bottom),
      Paint()..color = colors.outlineVariant,
    );
    final square = (laneHeight / 4).clamp(10.0, 18.0);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(finish - square, top, finish + square, bottom))
      ..drawColor(colors.tertiaryContainer, BlendMode.src);
    final dark = Paint()..color = colors.onTertiaryContainer;
    for (var row = 0; top + row * square < bottom; row++) {
      final left = row.isEven ? finish - square : finish;
      canvas.drawRect(
        Rect.fromLTWH(left, top + row * square, square, square),
        dark,
      );
    }
    canvas.restore();
  }

  void _drawRunner(
    Canvas canvas, {
    required double ground,
    required double scale,
    required double finish,
    required double distance,
    required Color body,
    required void Function(Runner runner) drawHead,
    bool isTired = false,
  }) {
    final way = (finish - start) * distance;
    // Everybody ends on a full step, which is the best for the photo.
    final steps = (way / (scale * 110) * 2).ceil() / 2;
    canvas
      ..save()
      ..translate(start + way * run.value, ground - 9 * scale)
      ..scale(scale);
    final runner = Runner(canvas, body: body);
    if (phase == RacePhase.ready || (distance == 0 && !warmUp.isAnimating)) {
      runner.stand();
    } else if (warmUp.isAnimating) {
      runner.run(warmUp.value);
    } else if (isTired) {
      runner.walk(steps * run.value);
    } else {
      runner.run(steps * run.value);
    }
    drawHead(runner);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RunnersPainter old) =>
      old.phase != phase ||
      old.racers != racers ||
      old.mood != mood ||
      old.hour != hour ||
      old.minute != minute ||
      old.laneHeight != laneHeight ||
      old.start != start ||
      old.end != end ||
      old.colors != colors;
}
