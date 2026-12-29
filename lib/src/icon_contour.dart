/// @docImport 'icon_effect.dart';
/// @docImport 'icon_geometry.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/widgets.dart';

import 'ink.dart';
import 'polybezier.dart';
import 'projection_3d.dart';

/// One line of an icon: a single subpath, held as the curves its SVG drew.
///
/// Everything an effect needs is measured once and kept, and every stretch it
/// asks for is cut from the curve exactly, so a moving line is as smooth as a
/// still one at any size.
class IconContour {
  /// A contour of straight lines through [points].
  ///
  /// [cumLength] is the running length at each point, as [IconContour.cumLength]
  /// reports it. Icons parsed from SVG build their own contours; this is for
  /// geometry you generate yourself.
  IconContour(List<Offset> points, List<double> cumLength, bool isClosed)
    : curve = Polybezier.through(points, isClosed: isClosed),
      _sampleStep = 0,
      _points = points,
      _cumLength = cumLength;

  /// A contour along [curve], whose [points] are spaced by at most
  /// [sampleStep].
  @internal
  IconContour.along(this.curve, {double sampleStep = 0.6})
    : assert(sampleStep > 0, 'sampleStep must be > 0 (got $sampleStep)'),
      _sampleStep = sampleStep;

  /// The geometry itself.
  @internal
  final Polybezier curve;

  final double _sampleStep;
  List<Offset>? _points;
  List<double>? _cumLength;

  /// Points along the line in viewBox space, close enough together to displace
  /// one by one: never further apart than the sample step the icon was loaded
  /// with, and always including every corner.
  ///
  /// Sampled on first use. The built-in effects draw from the curves and never
  /// ask, so it costs nothing until a custom effect wants it.
  List<Offset> get points => _points ?? _sample().$1;

  /// Arc length from the start of the line to each of [points], beginning at 0
  /// and ending at [length].
  List<double> get cumLength => _cumLength ?? _sample().$2;

  (List<Offset>, List<double>) _sample() {
    final points = <Offset>[Offset(curve.xy[0], curve.xy[1])];
    final lengths = <double>[0];
    for (var k = 0; k < curve.segments; k++) {
      final from = curve.lengths[k], to = curve.lengths[k + 1];
      final n = ((to - from) / _sampleStep).ceil().clamp(1, 4096);
      for (var i = 1; i < n; i++) {
        final s = from + (to - from) * i / n;
        points.add(curve.pointAt(s));
        lengths.add(s);
      }
      points.add(Offset(curve.xy[6 * k + 6], curve.xy[6 * k + 7]));
      lengths.add(to);
    }
    return (_points = points, _cumLength = lengths);
  }

  /// Whether the source subpath returns to its start.
  bool get isClosed => curve.isClosed;

  /// Arc length of the whole line, in viewBox units.
  double get length => curve.length;

  /// The balance point of the line, each stretch weighing what it measures.
  Offset get centroid => curve.centroid;

  /// The tight bounding box of the line itself, without its stroke.
  Rect get bounds => curve.bounds;

  /// The whole line as a path, built once and shared. To move it, transform the
  /// canvas and draw it; never add to it.
  Path get path => curve.path;

  /// The same as [path], under the name it had when a contour was a polygon.
  Path get polygon => curve.path;

  /// The point [distance] along the line, clamped to its ends.
  Offset pointAt(double distance) => curve.pointAt(distance);

  /// The unit direction of travel [distance] along the line.
  Offset tangentAt(double distance) => curve.tangentAt(distance);

  /// Adds the stretch between arc lengths [from] and [to] to [out]. Covering
  /// the whole of a closed line closes it.
  void appendRange(Path out, double from, double to) =>
      curve.appendRange(out, from, to);
}

/// One independently movable part of an icon: a stroked line, or a filled
/// figure together with the holes cut out of it.
///
/// Effects that move an icon's parts separately walk [IconGeometry.pieces]
/// rather than its contours, so a hole always travels with the shape around it,
/// and each part is inked the way its SVG authored it. In an outline icon every
/// line is its own piece, in document order.
class IconPiece {
  /// A piece made of [contours], painted as [ink] says.
  @internal
  IconPiece(this.contours, this.ink) : assert(contours.isNotEmpty);

  /// The lines of this piece: one for a stroke, the outline and its holes for a
  /// filled figure.
  final List<IconContour> contours;

  /// How the piece is painted.
  @internal
  final Ink ink;

  /// Whether the piece is a filled silhouette with no stroke of its own.
  bool get isFill => ink.fill && !ink.stroke;

  /// The opacity the SVG gave this piece, such as the light half of a duotone
  /// icon. Already applied by [paint].
  double get opacity => ink.opacity;

  /// Total arc length of [contours].
  late final double length = contours.fold(0, (sum, c) => sum + c.length);

  /// The longest line, which for a filled figure is its outer edge.
  late final IconContour outline = contours.reduce(
    (a, b) => b.length > a.length ? b : a,
  );

  /// The balance point the piece turns and scales about.
  Offset get centroid => outline.centroid;

  /// The box around the piece, without its stroke.
  late final Rect bounds = contours
      .map((c) => c.bounds)
      .reduce((a, b) => a.expandToInclude(b));

  /// The whole piece as a path, built once and shared.
  late final Path path =
      contours.length == 1 && !ink.fill
          ? contours.single.path
          : _join(contours, ink.fillType);

  static Path _join(List<IconContour> contours, PathFillType fillType) {
    final path = Path()..fillType = fillType;
    for (final c in contours) {
      c.curve.appendTo(path);
    }
    return path;
  }

  /// Paints the piece at rest, faded to [alpha], with the colour and stroke
  /// width of [pen].
  ///
  /// The pen is borrowed: a piece that is filled, translucent or drawn at its
  /// own weight restyles it for one draw and hands it back unchanged.
  void paint(Canvas canvas, Paint pen, {double alpha = 1}) =>
      paintAs(canvas, path, pen, alpha: alpha);

  /// Paints [shape], some version of this piece's outline, inked as the piece
  /// is.
  @internal
  void paintAs(Canvas canvas, Path shape, Paint pen, {double alpha = 1}) {
    final a = alpha * ink.opacity;
    if (ink.fill) {
      drawInk(canvas, shape, pen, style: PaintingStyle.fill, alpha: a);
    }
    if (ink.stroke) strokeAs(canvas, shape, pen, alpha: a);
  }

  /// Strokes [shape] with this piece's own line, [weight] scaling its width.
  @internal
  void strokeAs(
    Canvas canvas,
    Path shape,
    Paint pen, {
    double alpha = 1,
    double weight = 1,
  }) => drawInk(
    canvas,
    shape,
    pen,
    style: PaintingStyle.stroke,
    alpha: alpha,
    width: pen.strokeWidth * ink.weight * weight,
    cap: ink.cap,
    join: ink.join,
  );

  /// Paints the piece as seen through [view], its line at constant width.
  @internal
  void paintThrough(
    Canvas canvas,
    PlaneView view,
    Paint pen, {
    double alpha = 1,
    double edge = 0,
  }) {
    final shape = scratchPath()..fillType = ink.fillType;
    for (final c in contours) {
      c.curve.appendProjected(shape, view);
    }
    paintAs(canvas, shape, pen, alpha: alpha);
    if (edge > 0 && !ink.stroke) {
      drawInk(
        canvas,
        shape,
        pen,
        style: PaintingStyle.stroke,
        alpha: alpha * ink.opacity,
        width: edge,
      );
    }
  }

  /// How far into a filled piece's draw its interior starts to flood, and how
  /// far in its outline has been traced all the way round.
  static const double _floodFrom = 0.45;
  static const double _tracedBy = 0.75;

  /// Paints the stretch of the piece between the fractions [from] and [to] of
  /// its length: a pen part way through drawing it, or lifting off it.
  ///
  /// A line simply shows that stretch. A filled figure has no line to show, so
  /// the pen traces its outline and the interior floods in behind it as the
  /// trace completes. By the time the whole of it is covered the tracing line
  /// has thinned away and what is left is exactly [paint].
  ///
  /// [weight] scales the line's width.
  void paintRange(
    Canvas canvas,
    Paint pen,
    double from,
    double to, {
    double alpha = 1,
    double weight = 1,
  }) {
    final span = to - from;
    if (span <= 0 || alpha <= 0) return;
    if (span >= 1 && weight == 1) return paint(canvas, pen, alpha: alpha);

    final a = alpha * ink.opacity;
    if (ink.fill) {
      final flood = _smooth((span - _floodFrom) / (1 - _floodFrom));
      if (flood > 0) {
        drawInk(canvas, path, pen, style: PaintingStyle.fill, alpha: a * flood);
      }
      // The outline runs ahead of the flood, from whichever end is anchored.
      final traced = math.min(1.0, span / _tracedBy);
      if (from <= 0) {
        to = traced;
      } else {
        from = 1 - traced;
        to = 1;
      }
      if (!ink.stroke) {
        final width = pen.strokeWidth * 0.5 * (1 - flood);
        if (width < 0.05) return;
        drawInk(
          canvas,
          _stretch(from, to),
          pen,
          style: PaintingStyle.stroke,
          alpha: a,
          width: width,
        );
        return;
      }
    }
    strokeAs(canvas, _stretch(from, to), pen, alpha: a, weight: weight);
  }

  Path _stretch(double from, double to) {
    final shape = scratchPath();
    for (final c in contours) {
      c.curve.appendRange(shape, from * c.length, to * c.length);
    }
    return shape;
  }

  static double _smooth(double x) {
    final u = x.clamp(0.0, 1.0);
    return u * u * (3 - 2 * u);
  }
}
