import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';

/// A **shuffle** of the icon's own layers: each drops away as it fades and
/// comes back in from above, nearest first, like cards dealt through a stack.
class IconShuffle extends IconEffect with IconEffectEquality {
  /// Shuffles once over [duration].
  const IconShuffle({
    this.duration = IconMotion.iconPress,
    this.drop = 5,
    this.enter = 4,
    this.span = 0.6,
    this.holdBottom = 0,
  }) : assert(span > 0 && span <= 1, 'span is a share of the timeline');

  @override
  final Duration duration;

  /// How far a layer falls as it leaves, in viewBox units.
  final double drop;

  /// How far above its place it comes back from.
  final double enter;

  /// How long each layer's turn lasts, as a share of the timeline. What is left
  /// staggers them.
  final double span;

  /// How many of the lowest pieces stay put: 1 keeps an inbox's tray still
  /// while its papers shuffle.
  final int holdBottom;

  @override
  List<Object?> get props => <Object?>[duration, drop, enter, span, holdBottom];

  // Out and in overlap, so a layer cross-fades with itself and never blinks.
  static const double _outEnd = 0.55;
  static const double _inStart = 0.45;

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    if (t <= 0 || t >= 1) return geom.paint(canvas, paint);
    // Painted top down, so the nearest layer ends up in front.
    final pieces = geom.piecesTopDown;
    final n = pieces.length;
    final moving = (n - holdBottom).clamp(0, n);

    for (var i = 0; i < n; i++) {
      if (i >= moving) {
        pieces[i].paint(canvas, paint);
        continue;
      }
      // The nearest layer goes first: it is the one a hand would take.
      final start = moving > 1
          ? (moving - 1 - i) / (moving - 1) * (1 - span)
          : 0.0;
      final local = ((t - start) / span).clamp(0.0, 1.0);

      final out = (local / _outEnd).clamp(0.0, 1.0);
      if (out < 1) {
        final e = Curves.easeInCubic.transform(out);
        canvas.save();
        canvas.translate(0, drop * e);
        pieces[i].paint(canvas, paint, alpha: 1 - e);
        canvas.restore();
      }
      final back = ((local - _inStart) / (1 - _inStart)).clamp(0.0, 1.0);
      if (back > 0) {
        final e = IconicEase.arrive.transform(back);
        canvas.save();
        canvas.translate(0, -enter * (1 - e));
        pieces[i].paint(canvas, paint, alpha: e);
        canvas.restore();
      }
    }
  }
}
