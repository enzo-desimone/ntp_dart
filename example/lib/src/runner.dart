import 'dart:math';
import 'dart:ui';

/// How the device compares with the real time.
enum Mood { waiting, late, onTime, ahead }

/// An arm or a leg: the angles of its two halves, in degrees.
///
/// 0 points down, 90 points forward.
typedef _Limb = (double, double);

// Four moments of a step: in front, on the ground, behind, coming back.
const List<_Limb> _runningLeg = [(73, -10), (12, -16), (-33, -94), (35, -88)];
const List<_Limb> _runningArm = [(50, 129), (-14, 58), (-82, -27), (-14, 58)];
const List<_Limb> _walkingLeg = [(24, -18), (0, -6), (-29, -39), (8, -46)];
const List<_Limb> _walkingArm = [(32, -37), (6, -6), (-23, 17), (6, -6)];

/// Somebody who runs with a clock, or a phone, instead of the head.
///
/// The drawing is 145 units high. Its hips are at x = 0, and the ground is at
/// y = 0.
class Runner {
  Runner(this.canvas, {required this.body});

  final Canvas canvas;

  /// The colour of the body, and of the edge of the head.
  final Color body;

  late final _line = Paint()
    ..color = body
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// [step] counts the steps: 0.5 is with the legs swapped.
  void run(double step) => _draw(
    shoulder: const Offset(10, -84),
    legs: (_at(_runningLeg, step), _at(_runningLeg, step + 0.5)),
    legLength: 34,
    arms: (_at(_runningArm, step), _at(_runningArm, step + 0.5)),
    lift: 5 * sin(step * 4 * pi).abs(),
  );

  void walk(double step) => _draw(
    shoulder: const Offset(6, -84),
    legs: (_at(_walkingLeg, step), _at(_walkingLeg, step + 0.5)),
    legLength: 25,
    arms: (_at(_walkingArm, step), _at(_walkingArm, step + 0.5)),
  );

  void stand() => _draw(
    shoulder: const Offset(2, -84),
    legs: ((16, 8), (-16, -10)),
    legLength: 24,
    arms: ((20, 32), (-20, -8)),
  );

  /// The position of the head, for the last pose.
  Offset _head = Offset.zero;

  void _draw({
    required Offset shoulder,
    required (_Limb, _Limb) legs,
    required double legLength,
    required (_Limb, _Limb) arms,
    double lift = 0,
  }) {
    final up = Offset(0, -lift);
    final hips = const Offset(0, -47) + up;
    shoulder += up;
    _head = shoulder + Offset(shoulder.dx * 0.9 + 3, -35);
    _limb(hips, legs.$2, legLength, 15);
    _limb(shoulder, arms.$2, 27, 12);
    canvas.drawLine(shoulder, hips, _line..strokeWidth = 22);
    _limb(hips, legs.$1, legLength, 15);
    _limb(shoulder, arms.$1, 27, 12);
  }

  /// Both halves of the limb are [length] long.
  void _limb(Offset from, _Limb limb, double length, double width) {
    Offset towards(double degrees) => Offset(
      sin(degrees * pi / 180) * length,
      cos(degrees * pi / 180) * length,
    );
    final joint = from + towards(limb.$1);
    final end = joint + towards(limb.$2);
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..lineTo(joint.dx, joint.dy)
      ..lineTo(end.dx, end.dy);
    canvas.drawPath(path, _line..strokeWidth = width);
  }

  static _Limb _at(List<_Limb> moments, double step) {
    final position = step % 1 * moments.length;
    final index = position.floor();
    final (a1, a2) = moments[index % moments.length];
    final (b1, b2) = moments[(index + 1) % moments.length];
    final t = position - index;
    return (lerpDouble(a1, b1, t)!, lerpDouble(a2, b2, t)!);
  }

  /// A clock that shows [hour] and [minute].
  void clockHead({
    required Color face,
    required Color hands,
    required int hour,
    required int minute,
  }) {
    canvas
      ..drawCircle(_head, 25, Paint()..color = face)
      ..drawCircle(_head, 25, _line..strokeWidth = 7);
    final hand = Paint()
      ..color = hands
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    void drawHand(double turns, double length) => canvas.drawLine(
      _head,
      _head + Offset(sin(turns * 2 * pi), -cos(turns * 2 * pi)) * length,
      hand,
    );
    drawHand((hour + minute / 60) / 12, 10);
    drawHand(minute / 60, 15.5);
  }

  /// A phone with a face.
  void phoneHead({
    required Color screen,
    required Color face,
    required Mood mood,
  }) {
    const phone = Rect.fromLTRB(-20, -38, 20, 24);
    final shape = RRect.fromRectAndRadius(phone, const Radius.circular(9));
    canvas
      ..save()
      ..translate(_head.dx, _head.dy)
      ..rotate(switch (mood) {
        Mood.waiting => 0,
        Mood.late => 0.24,
        Mood.onTime || Mood.ahead => 0.1,
      })
      ..drawRRect(shape, Paint()..color = screen)
      ..drawRRect(shape, _line..strokeWidth = 7);
    final line = Paint()
      ..color = face
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    final eyes = Paint()..color = face;
    canvas
      ..drawCircle(const Offset(-8, -12), 3.5, eyes)
      ..drawCircle(const Offset(8, -12), 3.5, eyes);
    switch (mood) {
      case Mood.waiting:
        canvas.drawLine(const Offset(-6, 5), const Offset(6, 5), line);
      case Mood.late:
        canvas.drawPath(
          Path()
            ..moveTo(-7, 8)
            ..quadraticBezierTo(0, -1, 7, 8),
          line,
        );
      case Mood.onTime:
        canvas.drawPath(
          Path()
            ..moveTo(-8, 1)
            ..quadraticBezierTo(0, 11, 8, 1),
          line,
        );
      case Mood.ahead:
        canvas.drawCircle(const Offset(0, 5), 4, line);
    }
    canvas.restore();
  }
}
