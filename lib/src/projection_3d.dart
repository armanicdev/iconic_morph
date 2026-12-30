/// @docImport 'effects/icon_detail_spin.dart';
/// @docImport 'effects/icon_grid_pop.dart';
/// @docImport 'effects/icon_spin3d.dart';
library;

import 'dart:math' as math;
import 'dart:ui';

/// Which way a glyph tumbles in depth.
enum Spin3DAxis {
  /// Spin about the vertical axis: left and right edges swing in depth, the
  /// familiar card flip.
  vertical,

  /// Spin about the horizontal axis: top and bottom edges swing in depth.
  horizontal,
}

/// The icon's own plane as an eye in front of it sees it: turned in depth,
/// stretched, or grown, about a centre.
///
/// A flat glyph needs none of a 4×4 matrix's third dimension. The turn and the
/// perspective divide collapse to six numbers, worked out once per frame.
final class PlaneView {
  const PlaneView._(
    this._cx,
    this._cy,
    this._xx,
    this._xy,
    this._yx,
    this._yy,
    this._wx,
    this._wy,
  );

  /// The plane turned by [angleX] about its horizontal axis and then by
  /// [angleY] about its vertical one, both through [center], seen with
  /// [perspective] (one over the eye's distance) and [scale] times the size. The
  /// vanishing point is the centre, so a turn never makes the glyph drift.
  factory PlaneView.turned(
    Offset center, {
    double angleX = 0,
    double angleY = 0,
    double scale = 1,
    required double perspective,
  }) {
    final cosX = math.cos(angleX), sinX = math.sin(angleX);
    final cosY = math.cos(angleY), sinY = math.sin(angleY);
    return PlaneView._(
      center.dx,
      center.dy,
      scale * cosY,
      scale * sinX * sinY,
      0,
      scale * cosX,
      perspective * sinY,
      -perspective * sinX * cosY,
    );
  }

  /// The plane at [scale] times its size about [center].
  PlaneView.scaled(Offset center, double scale)
    : this._(center.dx, center.dy, scale, 0, 0, scale, 0, 0);

  /// The plane stretched by [scale] about [center], along the unit vector [way]
  /// and no other. Drawing through this, rather than scaling the canvas,
  /// squeezes the shape and leaves the line at its true weight.
  factory PlaneView.stretched(Offset center, Offset way, double scale) {
    final k = scale - 1, x = way.dx, y = way.dy;
    return PlaneView._(
      center.dx,
      center.dy,
      1 + k * x * x,
      k * x * y,
      k * x * y,
      1 + k * y * y,
      0,
      0,
    );
  }

  final double _cx, _cy, _xx, _xy, _yx, _yy, _wx, _wy;

  /// How far ([x], [y]) sits from the eye, 1 being the plane's own distance.
  /// Held above zero: a perspective strong enough to put part of a glyph
  /// behind the eye would otherwise turn it inside out.
  double depth(double x, double y) {
    final w = 1 + _wx * (x - _cx) + _wy * (y - _cy);
    return w < 0.05 ? 0.05 : w;
  }

  /// Where ([x], [y]) lands across the view, given its [depth].
  double x(double x, double y, double depth) =>
      _cx + ((x - _cx) * _xx + (y - _cy) * _xy) / depth;

  /// Where ([x], [y]) lands down the view, given its [depth].
  double y(double x, double y, double depth) =>
      _cy + ((x - _cx) * _yx + (y - _cy) * _yy) / depth;
}

/// Projects an icon's lines through a turn in depth, to be stroked **after**
/// the projection at a constant width.
///
/// This is the engine's 3D trick. Rotating an already-stroked picture thins the
/// line to nothing edge-on; projecting only the geometry lets the shape
/// foreshorten to a sliver while the line keeps its weight, the look of a real
/// object turning.
///
/// [IconSpin3D] is built on it, as are the morph's 3D assemble and the pieces
/// of [IconDetailSpin] and [IconGridPop] that turn.
class Projector3D {
  /// A projector with the given [perspective] and [axis].
  const Projector3D({
    this.perspective = 0.0026,
    this.axis = Spin3DAxis.vertical,
  });

  /// Entry angle for a flip-in: just past edge-on, so a glyph swinging in from
  /// here reads as arriving from behind the plane.
  static const double kEdgeOnEntryAngle = -math.pi / 2 * 1.12;

  /// Perspective strength: one over the eye's distance, in viewBox units.
  /// Around 0.002 is a clean UI tilt; ten times that is a dramatic snap.
  final double perspective;

  /// The axis the glyph turns about.
  final Spin3DAxis axis;

  /// Where the viewBox point [p] lands once the glyph has turned by [angle].
  Offset project(Offset p, double angle, double center) {
    final view = viewAt(angle, center);
    final w = view.depth(p.dx, p.dy);
    return Offset(view.x(p.dx, p.dy, w), view.y(p.dx, p.dy, w));
  }

  /// A polyline through [points] once the glyph has turned by [angle].
  Path projectPolyline(
    List<Offset> points,
    double angle,
    double center, {
    bool closed = false,
  }) {
    final view = viewAt(angle, center);
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final w = view.depth(p.dx, p.dy);
      final x = view.x(p.dx, p.dy, w), y = view.y(p.dx, p.dy, w);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    if (closed && points.isNotEmpty) path.close();
    return path;
  }
}

/// The workings of a projector, for the rest of the package. Not exported.
extension ProjectorInternals on Projector3D {
  /// The view of a glyph turned by [angle] about the middle of its box.
  PlaneView viewAt(double angle, double center) => PlaneView.turned(
    Offset(center, center),
    angleX: axis == Spin3DAxis.horizontal ? angle : 0,
    angleY: axis == Spin3DAxis.vertical ? angle : 0,
    perspective: perspective,
  );
}
