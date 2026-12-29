import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';

/// A pulse of stroke **weight**: the line thickens and settles back, with a
/// touch of scale. A quiet "saved" that no bitmap icon could give, and calmer
/// than a bounce.
class IconWeightPulse extends IconEffect with IconEffectEquality {
  /// Pulses once over [duration].
  const IconWeightPulse({
    this.duration = IconMotion.iconWeightPulse,
    this.weightGain = 0.6,
    this.scaleGain = 0.05,
    this.loops = false,
    this.autoReverse = false,
  });

  /// A slow heartbeat that never stops.
  const IconWeightPulse.heartbeat({
    Duration duration = IconMotion.iconBreathe,
    double weightGain = 0.45,
    double scaleGain = 0.03,
  }) : this(
         duration: duration,
         weightGain: weightGain,
         scaleGain: scaleGain,
         loops: true,
         autoReverse: true,
       );

  @override
  final Duration duration;

  /// How much heavier the line gets: 0.6 is 60%.
  final double weightGain;

  /// How much larger the icon gets: 0.05 is 5%.
  final double scaleGain;

  @override
  final bool loops;

  @override
  final bool autoReverse;

  @override
  List<Object?> get props => <Object?>[
    duration,
    weightGain,
    scaleGain,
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
    // A ping-pong loop comes back by itself; a single pulse has to go up and
    // down in one pass.
    final pulse =
        loops && autoReverse
            ? IconicEase.glide.transform(t)
            : math.sin(math.pi * t);
    final c = size.width / 2;
    canvas.save();
    canvas.translate(c, c);
    canvas.scale(1 + scaleGain * pulse);
    canvas.translate(-c, -c);
    geom.paintSwollen(canvas, paint, weightGain * pulse);
    canvas.restore();
  }
}
