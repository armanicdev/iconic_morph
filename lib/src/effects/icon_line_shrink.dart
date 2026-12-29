import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../icon_contour.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';
import '../projection_3d.dart';

/// A **ripple** through an icon's lines: from the top down, each pulls in along
/// its length and springs back. Made for the bars of a menu glyph.
///
/// Only the line gets shorter. Its weight and its round ends stay as they were.
class IconLineShrink extends IconEffect with IconEffectEquality {
  /// Ripples once over [duration].
  const IconLineShrink({
    this.duration = IconMotion.iconPress,
    this.shrink = 10,
    this.span = 0.6,
  }) : assert(span > 0 && span <= 1, 'span is a share of the timeline');

  @override
  final Duration duration;

  /// How much shorter a line gets at its shortest, in viewBox units.
  final double shrink;

  /// How long each line's turn lasts, as a share of the timeline. What is left
  /// staggers them.
  final double span;

  @override
  List<Object?> get props => <Object?>[duration, shrink, span];

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    final pieces = geom.piecesTopDown;
    final n = pieces.length;
    for (var i = 0; i < n; i++) {
      final start = n > 1 ? i / (n - 1) * (1 - span) : 0.0;
      final local = ((t - start) / span).clamp(0.0, 1.0);
      final hump = math.sin(math.pi * local);
      if (hump <= 1e-6) {
        pieces[i].paint(canvas, paint);
        continue;
      }
      final box = pieces[i].bounds;
      final wide = box.width >= box.height;
      final long = wide ? box.width : box.height;
      final shortest = long <= shrink ? 0.05 : (long - shrink) / long;
      final k = 1 - (1 - shortest) * hump;
      pieces[i].paintThrough(
        canvas,
        PlaneView.scaled(box.center, wide ? k : 1, wide ? 1 : k),
        paint,
      );
    }
  }
}
