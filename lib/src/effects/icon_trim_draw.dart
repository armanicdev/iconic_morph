import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../ink.dart';
import '../motion.dart';
import '../stroke_taper.dart';

/// Draws the icon on as a pen would, from nothing to its full length.
///
/// The leading edge moves along the curve itself, smoothly at any size. A
/// filled silhouette has its outline traced and its interior flood in behind.
class IconTrimDraw extends IconEffect with IconEffectEquality {
  /// Draws the icon on over [duration].
  const IconTrimDraw({
    this.duration = IconMotion.iconDraw,
    this.curve = IconicEase.glide,
    this.continuous = true,
    this.reversed = false,
    this.loops = false,
    this.fade = StrokeTaper.kEndFade,
  });

  @override
  final Duration duration;

  /// How the pen accelerates.
  final Curve curve;

  /// Whether one pen draws each line after the last. Otherwise every line draws
  /// itself at once, and the icon blooms.
  final bool continuous;

  /// Whether to erase the icon rather than draw it. It then waits complete, and
  /// ends with nothing left.
  final bool reversed;

  /// Share of the timeline the ink takes to fade in as the pen sets off, or out
  /// as an erase finishes. 0 turns it off.
  ///
  /// A round-ended stroke shorter than it is wide is a dot. Without this a
  /// draw-on begins, and an erase ends, on one that pops.
  final double fade;

  @override
  final bool loops;

  @override
  List<Object?> get props => <Object?>[
    duration,
    curve,
    continuous,
    reversed,
    fade,
    loops,
  ];

  @override
  double get restValue => reversed ? 0 : 1;

  @override
  bool get endsAtRest => !reversed;

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    final shown = reversed ? 1 - t : t;
    // Faded against the clock, not the eased length, so it lasts as long as it
    // says whatever the curve.
    final alpha = StrokeTaper.emerge(shown, fade);
    if (alpha <= 0) return;
    final e = curve.transform(t);
    final drawn = reversed ? 1 - e : e;
    if (drawn >= 1) return geom.paint(canvas, paint, alpha: alpha);

    var left = geom.totalLength * drawn;
    if (geom.isPlainLines) {
      return drawLine(canvas, paint, (path) {
        for (final c in geom.contours) {
          if (!continuous) {
            c.appendRange(path, 0, c.length * drawn);
            continue;
          }
          if (left <= 0) break;
          c.appendRange(path, 0, left);
          left -= c.length;
        }
      }, alpha: alpha);
    }
    drawTogether(canvas, paint, () {
      for (final piece in geom.pieces) {
        if (continuous && left <= 0) break;
        final share = continuous ? left / piece.length : drawn;
        piece.paintRange(canvas, paint, 0, share.clamp(0.0, 1.0), alpha: alpha);
        left -= piece.length;
      }
    });
  }
}
