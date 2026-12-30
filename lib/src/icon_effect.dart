/// @docImport 'animated_icon.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'easing.dart';
import 'icon_canvas.dart';
import 'icon_contour.dart';
import 'icon_geometry.dart';
import 'ink.dart';

/// The stroke width most icon sets are drawn at: 2 on a 24-unit box.
///
/// Icons are stroked at the width their own SVG names, which where it speaks of a
/// stroke but not of its width is 1, as in any browser. This is what stands in
/// for an SVG that says nothing at all, and a handy value to pass when you want
/// every icon at the same weight.
const double kIconStrokeWidth = 2;

/// An icon animation: given an [IconGeometry] and a progress, it paints one
/// frame.
///
/// To write your own:
///
///  * **Hold no state.** One instance is shared by every frame, icon and widget
///    that uses it.
///  * **Ease inside [paint].** The progress arrives linear in time, so an
///    effect composes inside an [IconSequence], which hands each step its own
///    stretch of the clock.
///  * **Draw in viewBox space.** The canvas is already scaled, and the pen
///    already has the icon's colour, weight, caps and joins, and fills where the
///    icon is solid. It is made anew for every frame, so change it as you like.
///  * **Draw pieces, not contours**, with [IconPiece.paint] or
///    [IconGeometry.paint]. A hole in a solid icon is a contour too, and filled
///    by itself it is no hole.
///  * **Give settings value equality**, most simply with [IconEffectEquality].
///    A widget restarts its animation when it is handed a different effect, and
///    without equality every rebuild of the parent hands it one.
@immutable
abstract class IconEffect {
  /// Lets subclasses be const.
  const IconEffect();

  /// How long one cycle takes.
  Duration get duration;

  /// Whether the effect repeats for as long as it is on screen.
  bool get loops => false;

  /// Whether a looping effect runs forward and back rather than starting over.
  bool get autoReverse => false;

  /// The progress at which the icon simply looks like itself: 1 for a draw-on,
  /// which rests complete, and 0 for a spin, which rests facing forward.
  ///
  /// It is where the icon waits to be played, where it returns when it is
  /// stopped, where a loop that runs forward and back sets off from, and where
  /// any loop stays under reduced motion. A play that has run its course ends at
  /// 1, whatever this is.
  double get restValue => 0;

  /// Whether the icon looks like itself at 1 as well, where a play leaves it.
  ///
  /// It does unless the effect takes the icon away, or turns it over. One that
  /// does leave it as it was goes on to the end when it is stopped shortly
  /// before, rather than all the way back to [restValue].
  bool get endsAtRest => true;

  /// The progress from which a cycle holds still until the next one begins, or
  /// 1 when it is always moving.
  ///
  /// A loop that acts and then waits, as a blink does, reports where the wait
  /// starts. The widget stops its clock there instead of redrawing an identical
  /// frame sixty times a second.
  double get stillFrom => 1;

  /// Paints one frame of [geom] at progress [t], 0..1. [size] is the icon's
  /// viewBox. [paint] is the pen to draw with, made for this frame alone, so
  /// change it as you like.
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  );
}

/// Value equality for an [IconEffect], from a list of its settings.
///
/// ```dart
/// class IconWobble extends IconEffect with IconEffectEquality {
///   const IconWobble({this.amount = 2});
///   final double amount;
///
///   @override
///   List<Object?> get props => [amount];
///   …
/// }
/// ```
mixin IconEffectEquality on IconEffect {
  /// Every setting that changes what the effect does.
  @protected
  List<Object?> get props;

  List<Object?> get _keys => <Object?>[
    for (final prop in props) ...keysOf(prop),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IconEffectEquality &&
          other.runtimeType == runtimeType &&
          listEquals(other._keys, _keys);

  @override
  int get hashCode => Object.hash(runtimeType, Object.hashAll(_keys));

  @override
  String toString() =>
      '${objectRuntimeType(this, 'IconEffect')}(${props.join(', ')})';
}

/// A copy of [base] with its alpha multiplied by [alpha], and optionally its
/// colour moved [towardT] of the way to [toward].
///
/// Returns [base] itself when nothing would change, so the common opaque case
/// allocates nothing.
Paint tintStroke(
  Paint base,
  double alpha, {
  Color? toward,
  double towardT = 0,
}) {
  final a = alpha.clamp(0.0, 1.0);
  final moves = toward != null && towardT > 0;
  if (a >= 1.0 && !moves) return base;
  // The moved colour keeps whatever alpha it ends up with: a translucent glow
  // should stay translucent.
  final color =
      moves
          ? Color.lerp(base.color, toward, towardT.clamp(0.0, 1.0))!
          : base.color;
  return Paint.from(base)
    ..color = color.withValues(alpha: (color.a * a).clamp(0.0, 1.0));
}

/// Adds the first [upTo] units of contour [c] to [path], cutting the curve
/// exactly where the pen is. Reaching the end of a closed contour closes it.
void appendContourUpTo(Path path, IconContour c, double upTo) =>
    c.appendRange(path, 0, upTo);

/// Adds the stretch of contour [c] between arc lengths [fromLen] and [toLen]
/// to [path].
///
/// Raising [fromLen] while [toLen] stays put drains a line toward its end, so
/// it leaves in the direction it was drawn instead of backing up the way it
/// came.
void appendContourRange(
  Path path,
  IconContour c,
  double fromLen,
  double toLen,
) => c.appendRange(path, fromLen, toLen);

/// Paints an [IconEffect], repainting as [progress] moves without rebuilding a
/// widget. [IconicAnimatedIcon] manages one for you; use it directly in a
/// [CustomPaint] to drive an effect with your own clock.
class IconEffectPainter extends CustomPainter {
  /// Paints [effect] on [geom] in [color], at the moment [progress] says.
  IconEffectPainter({
    required this.effect,
    required this.geom,
    required this.color,
    required this.progress,
    this.strokeWidth,
  }) : super(repaint: progress);

  /// What to play.
  final IconEffect effect;

  /// The icon to play it on.
  final IconGeometry geom;

  /// The colour the icon is tinted.
  final Color color;

  /// The clock, 0..1.
  final Animation<double> progress;

  /// Stroke width on a 24-unit box, or null for the icon's own.
  final double? strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final box = geom.viewBox;
    final t = progress.value.clamp(0.0, 1.0);
    // A new one for every frame, so that an effect may do with it as it likes.
    final pen = geom.pen(color, strokeWidth);
    canvas.save();
    layOnBox(canvas, size, box);
    if (color.a < 1 && geom.fadesAsOne) {
      drawAsOne(canvas, box, color, (solid) {
        effect.paint(canvas, Size.square(box), geom, t, pen..color = solid);
      });
    } else {
      effect.paint(canvas, Size.square(box), geom, t, pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(IconEffectPainter old) =>
      old.effect != effect ||
      !identical(old.geom, geom) ||
      old.color != color ||
      old.strokeWidth != strokeWidth ||
      // A stopped animation never notifies, so a new value has to show here.
      old.progress.value != progress.value;
}

/// One step of an [IconSequence]: an effect that plays between [start] and
/// [end] of the sequence's clock.
@immutable
class IconStep {
  /// Plays [effect] over the stretch from [start] to [end], both 0..1.
  const IconStep(this.effect, {required this.start, required this.end})
    : assert(start >= 0 && start <= 1, 'a step starts inside the sequence'),
      assert(end >= start && end <= 1, 'a step ends after it starts');

  /// What the step plays.
  final IconEffect effect;

  /// When it begins, as a fraction of the sequence.
  final double start;

  /// When it ends, as a fraction of the sequence.
  final double end;

  @override
  bool operator ==(Object other) =>
      other is IconStep &&
      other.effect == effect &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(effect, start, end);

  @override
  String toString() => '$effect from $start to $end';
}

/// Plays effects one after another on a single clock: draw the icon on, then
/// turn it.
///
/// ```dart
/// const IconSequence([
///   IconStep(IconTrimDraw(), start: 0, end: 0.6),
///   IconStep(IconSpin3D(), start: 0.6, end: 1),
/// ], duration: Duration(milliseconds: 1400))
/// ```
///
/// Steps are given in the order they start. Two whose windows overlap cross-fade
/// through the overlap. A finished step hands over to the next, and the last one
/// holds its final frame.
class IconSequence extends IconEffect with IconEffectEquality {
  /// Plays [steps] over [duration].
  const IconSequence(
    this.steps, {
    required this.duration,
    this.restValue = 1,
    this.loops = false,
    this.autoReverse = false,
  });

  /// The steps, in the order they start.
  final List<IconStep> steps;

  @override
  final Duration duration;

  @override
  final double restValue;

  @override
  bool get endsAtRest => steps.isEmpty || steps.last.effect.endsAtRest;

  @override
  final bool loops;

  @override
  final bool autoReverse;

  @override
  List<Object?> get props => <Object?>[
    ...steps,
    duration,
    restValue,
    loops,
    autoReverse,
  ];

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    if (steps.isEmpty) return geom.paint(canvas, paint);
    // Only the latest step to have started may hold its last frame. An earlier
    // one that kept painting would leave a still copy of the icon underneath.
    // And until the first has started, the icon waits as that will find it.
    final latest = math.max(0, steps.lastIndexWhere((s) => t >= s.start));
    final ink = paint.color;
    if (ink.a < 1 &&
        latest > 0 &&
        _through(steps[latest - 1], steps[latest], t) < math.pi / 2) {
      // Two at once would come out darker than either.
      return drawAsOne(canvas, size.width, ink, (solid) {
        this.paint(canvas, size, geom, t, Paint.from(paint)..color = solid);
      });
    }
    for (var i = 0; i <= latest; i++) {
      final step = steps[i];
      if (i != latest && (t < step.start || t >= step.end)) continue;
      final span = step.end - step.start;
      final local =
          span <= 0
              ? (t < step.start ? 0.0 : 1.0)
              : ((t - step.start) / span).clamp(0.0, 1.0);
      // The two sides of a cross-fade add up to about one icon's worth of ink
      // all the way through.
      var share = 1.0;
      if (i > 0) share *= math.sin(_through(steps[i - 1], step, t));
      if (i < latest) share *= math.cos(_through(step, steps[i + 1], t));
      if (share <= 0) continue;
      // Each has a pen to itself, whatever it does with it.
      final pen = Paint.from(paint);
      if (share < 1 && geom.fadesAsOne) {
        final faded = ink.withValues(alpha: ink.a * share);
        drawAsOne(canvas, size.width, faded, (solid) {
          step.effect.paint(canvas, size, geom, local, pen..color = solid);
        });
      } else {
        if (share < 1) pen.color = ink.withValues(alpha: ink.a * share);
        step.effect.paint(canvas, size, geom, local, pen);
      }
    }
  }

  /// How far [t] is through the overlap of two steps, as an angle from 0 to a
  /// quarter turn.
  static double _through(IconStep one, IconStep next, double t) {
    final overlap = one.end - next.start;
    return overlap <= 0
        ? math.pi / 2
        : ((t - next.start) / overlap).clamp(0.0, 1.0) * math.pi / 2;
  }
}
