import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../icon_contour.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../ink.dart';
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
    if (t <= 0 || t >= 1) return geom.paint(canvas, paint);
    final pieces = geom.piecesTopDown;
    final n = pieces.length;
    // Lines of a single ink go down in one draw.
    final together = geom.isPlainLines ? scratchPath() : null;
    for (var i = 0; i < n; i++) {
      final start = n > 1 ? i / (n - 1) * (1 - span) : 0.0;
      final local = ((t - start) / span).clamp(0.0, 1.0);
      final view = _pulledIn(pieces[i], math.sin(math.pi * local));
      if (together == null) {
        pieces[i].paintThrough(canvas, view, paint);
      } else {
        pieces[i].outline.curve.appendProjected(together, view);
      }
    }
    if (together != null) {
      drawInk(canvas, together, paint, style: PaintingStyle.stroke);
    }
  }

  /// [piece] seen shorter along its own length: the way a straight line runs, or
  /// the longer side of anything else.
  PlaneView _pulledIn(IconPiece piece, double hump) {
    final line = piece.outline.curve;
    final box = piece.bounds;
    final ends = line.pointAt(line.length) - line.pointAt(0);
    var long = ends.distance;
    final Offset way;
    if (!line.isClosed && long > 0.99 * line.length) {
      way = ends / long;
    } else {
      final wide = box.width >= box.height;
      long = wide ? box.width : box.height;
      way = wide ? const Offset(1, 0) : const Offset(0, 1);
    }
    final shortest = long <= shrink ? 0.05 : (long - shrink) / long;
    return PlaneView.stretched(box.center, way, 1 - (1 - shortest) * hump);
  }
}
