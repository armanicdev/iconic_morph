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

// ── for the rest of the package ─────────────────────────────────────────────
//
// The library exports the two classes above and nothing else of this file.

/// What [setting] is to be compared by: itself, unless it is a curve of Flutter's
/// own, and then what that is made of.
///
/// Those are equal to nothing but themselves, so one that is not const would be
/// another curve in every build. A class derived from one speaks for itself.
List<Object?> keysOf(Object? setting) {
  if (setting is! Curve) return <Object?>[setting];
  final type = setting.runtimeType;
  final parts = switch (setting) {
    final Cubic c when type == Cubic => <Object?>[c.a, c.b, c.c, c.d],
    final ThreePointCubic c when type == ThreePointCubic => <Object?>[
      c.a1,
      c.b1,
      c.midpoint,
      c.a2,
      c.b2,
    ],
    final CatmullRomCurve c when type == CatmullRomCurve => <Object?>[
      c.tension,
      ...c.controlPoints,
    ],
    final Interval c when type == Interval => <Object?>[
      c.begin,
      c.end,
      ...keysOf(c.curve),
    ],
    final Split c when type == Split => <Object?>[
      c.split,
      ...keysOf(c.beginCurve),
      ...keysOf(c.endCurve),
    ],
    final FlippedCurve c when type == FlippedCurve => keysOf(c.curve),
    final ElasticInCurve c when type == ElasticInCurve => <Object?>[c.period],
    final ElasticOutCurve c when type == ElasticOutCurve => <Object?>[c.period],
    final ElasticInOutCurve c when type == ElasticInOutCurve => <Object?>[
      c.period,
    ],
    final Threshold c when type == Threshold => <Object?>[c.threshold],
    final SawTooth c when type == SawTooth => <Object?>[c.count],
    _ => null,
  };
  return parts == null ? <Object?>[setting] : <Object?>[type, ...parts];
}

/// Curves, evaluated to the last digit.
///
/// Flutter solves a cubic to a thousandth of its duration and no further, so what
/// it answers goes up in steps. A fade is none the worse for that. But the line of
/// a morph travels many times the width of its icon, and in a large one that is
/// scrubbed, or played slowly, it would stop and go.
extension FineCurve on Curve {
  /// What [transform] says of [t], without the steps.
  double at(double t) {
    final curve = this;
    if (t <= 0 || t >= 1) return curve.transform(t);
    if (curve.runtimeType == Cubic) {
      curve as Cubic;
      return _solve(curve.a, curve.b, curve.c, curve.d, t);
    }
    if (curve.runtimeType == ThreePointCubic) {
      curve as ThreePointCubic;
      final mid = curve.midpoint;
      final isFirst = t < mid.dx;
      final from = isFirst ? Offset.zero : mid;
      final a = isFirst ? curve.a1 : curve.a2,
          b = isFirst ? curve.b1 : curve.b2;
      final w = isFirst ? mid.dx : 1 - mid.dx;
      final h = isFirst ? mid.dy : 1 - mid.dy;
      final along = _solve(
        (a.dx - from.dx) / w,
        (a.dy - from.dy) / h,
        (b.dx - from.dx) / w,
        (b.dy - from.dy) / h,
        (t - from.dx) / w,
      );
      return from.dy + along * h;
    }
    return curve.transform(t);
  }

  /// The cubic from (0, 0) to (1, 1) with the handles ([a], [b]) and ([c], [d]),
  /// where it is [t] of the way across: Newton's method, kept inside a bracket.
  static double _solve(double a, double b, double c, double d, double t) {
    final cx = 3 * a, bx = 3 * c - 6 * a, ax = 1 - 3 * c + 3 * a;
    var lo = 0.0, hi = 1.0, u = t;
    for (var round = 0; round < 40; round++) {
      final miss = ((ax * u + bx) * u + cx) * u - t;
      if (miss.abs() < 1e-10) break;
      miss > 0 ? hi = u : lo = u;
      final slope = (3 * ax * u + 2 * bx) * u + cx;
      final next = slope > 1e-9 ? u - miss / slope : -1.0;
      u = next > lo && next < hi ? next : (lo + hi) / 2;
    }
    final cy = 3 * b, by = 3 * d - 6 * b, ay = 1 - 3 * d + 3 * b;
    return ((ay * u + by) * u + cy) * u;
  }
}
