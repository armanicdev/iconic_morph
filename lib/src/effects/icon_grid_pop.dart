import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../icon_contour.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../ink.dart';
import '../motion.dart';
import '../projection_3d.dart';

/// A staggered **pop** for a grid glyph: a circle, some squares and a plus.
/// Each part swells about its own centre and settles, circle first, then the
/// squares, then the plus, which also tumbles once in depth.
///
/// Parts are told apart by shape: open lines are the plus, and of the closed
/// ones the circle is the one nearest the top left.
class IconGridPop extends IconEffect with IconEffectEquality {
  /// Pops once over [duration].
  const IconGridPop({
    this.duration = IconMotion.iconPress,
    this.scaleAmp = 0.18,
    this.spinTurns = 1,
    this.tiltAmp = 0.32,
    this.perspective = 0.0026,
  });

  @override
  final Duration duration;

  /// How much larger a part gets at the top of its pop: 0.18 is 18%.
  final double scaleAmp;

  /// Turns the plus makes. Whole numbers land it flat.
  final double spinTurns;

  /// How far the plus leans as it turns, in radians, so that it tumbles rather
  /// than flips like a card. It is upright again by the end.
  final double tiltAmp;

  /// Perspective strength; see [Projector3D.perspective].
  final double perspective;

  @override
  List<Object?> get props => <Object?>[
    duration,
    scaleAmp,
    spinTurns,
    tiltAmp,
    perspective,
  ];

  static final Expando<_Grid> _grids = Expando<_Grid>('IconGridPop');

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    if (t <= 0 || t >= 1) return geom.paint(canvas, paint);
    final grid = _grids[geom] ??= _Grid(geom);
    drawTogether(canvas, paint, () {
      if (grid.circle != null) {
        _swell(canvas, grid.circle!, _hump(t, 0, 0.42), paint);
      }
      for (final square in grid.squares) {
        _swell(canvas, square, _hump(t, 0.20, 0.66), paint);
      }
      if (grid.plus.isNotEmpty) _turn(canvas, grid, t, paint);
    });
  }

  void _swell(Canvas canvas, IconPiece piece, double hump, Paint paint) =>
      hump <= 0
          ? piece.paint(canvas, paint)
          : piece.paintScaled(
            canvas,
            paint,
            piece.centroid,
            1 + scaleAmp * hump,
          );

  void _turn(Canvas canvas, _Grid grid, double t, Paint paint) {
    final hump = _hump(t, 0.38, 1);
    final local = ((t - 0.38) / 0.62).clamp(0.0, 1.0);
    final swollen = 1 + scaleAmp * hump;
    final view = PlaneView.turned(
      grid.plusCenter,
      angleX: tiltAmp * hump,
      angleY:
          spinTurns *
          2 *
          math.pi *
          Curves.easeInOutCubicEmphasized.transform(local),
      scale: swollen,
      perspective: perspective,
    );
    final width = paint.strokeWidth;
    paint.strokeWidth = width * swollen;
    for (final line in grid.plus) {
      line.paintThrough(canvas, view, paint);
    }
    paint.strokeWidth = width;
  }

  /// 0 → 1 → 0 as [t] crosses [from]..[to].
  static double _hump(double t, double from, double to) =>
      math.sin(math.pi * ((t - from) / (to - from)).clamp(0.0, 1.0));
}

/// Which piece is which, worked out once per icon.
final class _Grid {
  _Grid(IconGeometry geom) {
    double corner(IconPiece p) => p.centroid.dx + p.centroid.dy;
    var length = 0.0;
    var center = Offset.zero;
    for (final piece in geom.pieces) {
      if (!piece.outline.isClosed) {
        plus.add(piece);
        center += piece.centroid * piece.length;
        length += piece.length;
      } else {
        squares.add(piece);
        if (circle == null || corner(piece) < corner(circle!)) circle = piece;
      }
    }
    squares.remove(circle);
    plusCenter = length > 0 ? center / length : center;
  }

  IconPiece? circle;
  final List<IconPiece> squares = <IconPiece>[];
  final List<IconPiece> plus = <IconPiece>[];
  late final Offset plusCenter;
}
