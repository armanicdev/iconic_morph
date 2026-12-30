import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';

/// A gentle idle **breathe**: the icon swells a little about its centre and
/// settles back, over and over.
class IconBreathe extends IconEffect with IconEffectEquality {
  /// Breathes in over [duration], and out over the next.
  const IconBreathe({
    this.duration = IconMotion.iconBreathe,
    this.amplitude = 0.06,
    this.curve = Curves.easeInOut,
  });

  @override
  final Duration duration;

  /// How much larger the icon gets at the top of a breath: 0.06 is 6%.
  final double amplitude;

  /// How the breath accelerates.
  final Curve curve;

  @override
  List<Object?> get props => <Object?>[duration, amplitude, curve];

  @override
  bool get loops => true;

  @override
  bool get autoReverse => true;

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    final c = size.width / 2;
    canvas.save();
    canvas.translate(c, c);
    canvas.scale(1 + amplitude * curve.at(t));
    canvas.translate(-c, -c);
    geom.paint(canvas, paint);
    canvas.restore();
  }
}
