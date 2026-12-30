/// @docImport 'morph/morph_plan.dart';
/// @docImport 'morph/shape_morph.dart';
library;

import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart' show immutable;

/// Four ways to move, named for how they feel. The package's own motion is built
/// on them, and wherever it has a curve to set, any other [Curve] will do.
abstract final class IconicEase {
  /// Speeds up, slows down, evenly. Calm: for a change nobody asked for just
  /// now.
  static const Curve glide = Curves.easeInOutCubic;

  /// Already moving on the first frame, and all settling after that. For detail
  /// that answers a press.
  static const Curve arrive = Curves.easeOutCubic;

  /// Leaves decisively and lands gently. How a morph's line travels:
  /// [IconMorphPlan.curve].
  static const Curve flight = Cubic(0.25, 1.0, 0.5, 1.0);

  /// A spring, with a real launch speed and no overshoot. How native controls
  /// move, and how a shape morphs: [ShapeMorphSpec.curve].
  static const Curve snap = IconicSpringCurve();
}

/// A critically damped spring as a [Curve], so an ordinary
/// [AnimationController] can move like one.
///
/// A spring can already be moving when it starts, which no cubic can. That is
/// what makes a transition feel caused by the tap rather than scheduled after
/// it.
///
/// ```
/// progress(t) = 1 − (1 + (ω − v)·t) · e^(−ω·t)      scaled to reach 1 at t = 1
/// ```
@immutable
class IconicSpringCurve extends Curve {
  /// A spring of stiffness [omega], launched at [velocity].
  const IconicSpringCurve({this.omega = 7.0, this.velocity = 2.5})
    : assert(omega > 0, 'a spring needs positive stiffness');

  /// Stiffness: higher closes the gap sooner. The default is about 63% of the
  /// way by a quarter of the time and 90% by half.
  final double omega;

  /// Launch speed, where 1 is the average speed of the whole motion.
  ///
  /// Below [omega] the spring never overshoots, which suits line work: a line
  /// that passes its mark and returns looks as if it wobbled. Above [omega] it
  /// overshoots once, for a deliberate pop.
  final double velocity;

  @override
  double transformInternal(double t) {
    double p(double x) =>
        1 - (1 + (omega - velocity) * x) * math.exp(-omega * x);
    final end = p(1);
    // Launched hard enough away from its target, a spring has not got there by
    // the end, and scaling it to 1 would turn the whole curve upside down.
    assert(
      end > 0,
      'IconicSpringCurve(omega: $omega, velocity: $velocity) does not reach '
      'its target by t = 1 — raise omega or bring velocity toward 0.',
    );
    return p(t) / end;
  }

  @override
  bool operator ==(Object other) =>
      other is IconicSpringCurve &&
      other.omega == omega &&
      other.velocity == velocity;

  @override
  int get hashCode => Object.hash(omega, velocity);

  @override
  String toString() => 'IconicSpringCurve(omega: $omega, velocity: $velocity)';
}
