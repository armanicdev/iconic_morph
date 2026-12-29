import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';

/// A calm **assemble**: each piece drifts in from just outside its place while
/// it fades up, so the icon condenses into focus part by part.
///
/// A piece travels along the line from the icon's centre to itself. Later
/// pieces set off later, and all of them arrive together.
class IconConverge extends IconEffect with IconEffectEquality {
  /// Assembles the icon over [duration].
  const IconConverge({
    this.duration = IconMotion.iconConverge,
    this.curve = IconicEase.arrive,
    this.spread = 3.2,
    this.stagger = 0.12,
  });

  @override
  final Duration duration;

  /// How each piece settles.
  final Curve curve;

  /// How far out each piece starts, in viewBox units.
  final double spread;

  /// Delay from one piece to the next, as a fraction of the timeline. It
  /// shrinks to fit an icon of many pieces, so that the last always has at
  /// least half the timeline to drift in.
  final double stagger;

  static const double _latestStart = 0.5;

  @override
  List<Object?> get props => <Object?>[duration, curve, spread, stagger];

  @override
  double get restValue => 1;

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    if (t >= 1) return geom.paint(canvas, paint);
    final pieces = geom.pieces;
    final n = pieces.length;
    final center = size.center(Offset.zero);
    final step = n <= 1 ? 0.0 : stagger.clamp(0.0, _latestStart / (n - 1));

    for (var i = 0; i < n; i++) {
      final delay = step * i;
      final local = (t - delay) / (1 - delay);
      if (local <= 0) continue;
      final e = curve.transform(local.clamp(0.0, 1.0));

      final out = pieces[i].centroid - center;
      final distance = out.distance;
      // A piece dead in the centre has no way out of its own; give it up.
      final way = distance < 1e-3 ? const Offset(0, -1) : out / distance;
      final away = spread * (1 - e);
      canvas.save();
      canvas.translate(way.dx * away, way.dy * away);
      pieces[i].paint(canvas, paint, alpha: e.clamp(0.0, 1.0));
      canvas.restore();
    }
  }
}
