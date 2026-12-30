/// @docImport 'icon_effect.dart';
/// @docImport 'icon_geometry.dart';
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'ink.dart';
import 'polybezier.dart';
import 'projection_3d.dart';

/// One line of an icon: a single subpath, held as the curves its SVG drew.
///
/// It runs the way its author drew it. Only a tick always starts with its short
/// leg, as a hand writes one, even where the file has it the other way round.
///
/// Everything an effect needs is measured once and kept, and every stretch it
/// asks for is cut from the curve exactly, so a moving line is as smooth as a
/// still one at any size.
class IconContour {
  /// A contour of straight lines through [points].
  ///
  /// [cumLength] is the running length at each point, as [IconContour.cumLength]
  /// reports it. Points of a closed contour end with the one they begin with.
  /// Icons parsed from SVG build their own contours; this is for geometry you
  /// generate yourself.
  IconContour(List<Offset> points, List<double> cumLength, bool isClosed)
    : _curve = Polybezier.through(points, isClosed: isClosed),
      _sampleStep = 0,
      _points = points,
      _cumLength = cumLength;

  IconContour._(this._curve, this._sampleStep);

  final Polybezier _curve;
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
    final curve = _curve;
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
  bool get isClosed => _curve.isClosed;

  /// Arc length of the whole line, in viewBox units.
  double get length => _curve.length;

  /// The balance point of the line, each stretch weighing what it measures.
  Offset get centroid => _curve.centroid;

  /// The tight bounding box of the line itself, without its stroke.
  Rect get bounds => _curve.bounds;

  /// The whole line as a path, built once and shared. To move it, transform the
  /// canvas and draw it; never add to it.
  Path get path => _curve.path;

  /// The same as [path], under the name it had when a contour was a polygon.
  Path get polygon => _curve.path;

  /// The point [distance] along the line, clamped to its ends.
  Offset pointAt(double distance) => _curve.pointAt(distance);

  /// The unit direction of travel [distance] along the line.
  Offset tangentAt(double distance) => _curve.tangentAt(distance);

  /// Adds the stretch between arc lengths [from] and [to] to [out]. Covering
  /// the whole of a closed line closes it.
  void appendRange(Path out, double from, double to) =>
      _curve.appendRange(out, from, to);
}

/// One independently movable part of an icon: a stroked line, or a filled
/// figure together with the holes cut out of it.
///
/// Effects that move an icon's parts separately walk [IconGeometry.pieces]
/// rather than its contours, so a hole always travels with the shape around it,
/// and each part is inked the way its SVG authored it. In an outline icon every
/// line is its own piece, in document order.
class IconPiece {
  IconPiece._(this.contours, this._ink, this._shape)
    : assert(contours.isNotEmpty);

  /// The lines of this piece: one for a stroke, the outline and its holes for a
  /// filled figure.
  final List<IconContour> contours;

  final Ink _ink;
  final Object? _shape;

  /// Whether the piece is a filled silhouette with no stroke of its own.
  bool get isFill => ink.fill && !ink.stroke;

  /// The opacity the SVG gave this piece, such as the light half of a duotone
  /// icon. Already applied by [paint].
  double get opacity => ink.opacity;

  /// Total arc length of [contours].
  late final double length = contours.fold(0, (sum, c) => sum + c.length);

  /// The one line of a stroke, or the outer edge of a filled figure: whichever of
  /// its contours goes round the most.
  late final IconContour outline =
      contours.length == 1
          ? contours.single
          : contours.reduce((a, b) {
            final area = a.curve.doubleArea.abs();
            return b.curve.doubleArea.abs() > area ? b : a;
          });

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
      ink.paint(canvas, path, pen, alpha: alpha);

  /// How far into a filled piece's draw its interior starts to flood, and how
  /// far in its outline has been traced all the way round.
  static const double _floodFrom = 0.45;
  static const double _tracedBy = 0.75;

  /// Paints the stretch of the piece between the fractions [from] and [to] of
  /// its length: a pen part way through drawing it, or lifting off it.
  ///
  /// A line simply shows that stretch. A filled figure has no line to show, so
  /// the pen traces its outline, from the start if [from] is 0 and from the end
  /// otherwise, and the interior floods in behind it as the trace completes. By
  /// the time the whole of it is covered the tracing line has thinned away and
  /// what is left is exactly [paint].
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
    // The line a silhouette is traced with, having none of its own.
    var thread = 0.0;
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
      thread = pen.strokeWidth * 0.5 * (1 - flood);
    }
    void trace(Path path) {
      for (final c in contours) {
        c.curve.appendRange(path, from * c.length, to * c.length);
      }
    }

    if (ink.stroke) {
      ink.line(canvas, pen, trace, alpha: a, weight: weight);
    } else {
      drawLine(canvas, pen, trace, alpha: a, width: thread);
    }
  }

  static double _smooth(double x) {
    final u = x.clamp(0.0, 1.0);
    return u * u * (3 - 2 * u);
  }
}

// ── for the rest of the package ─────────────────────────────────────────────
//
// The library exports the two classes above and nothing else of this file, so
// what follows never turns up in the documentation or an editor's suggestions.

/// A contour along [curve], whose points are spaced by at most [sampleStep].
IconContour contourAlong(Polybezier curve, {double sampleStep = 0.6}) {
  assert(sampleStep > 0, 'sampleStep must be > 0 (got $sampleStep)');
  return IconContour._(curve, sampleStep);
}

/// A piece made of [contours], painted as [ink] says. Those that are given the same
/// [shape] were drawn as one.
IconPiece pieceOf(List<IconContour> contours, Ink ink, {Object? shape}) =>
    IconPiece._(contours, ink, shape);

/// The workings of a contour.
extension ContourInternals on IconContour {
  /// The geometry itself.
  Polybezier get curve => _curve;

  /// This contour at [k] times its size, about the origin.
  IconContour scaled(double k) =>
      IconContour._(_curve.scaled(k), _sampleStep * k)
        .._points = _points?.map((p) => p * k).toList()
        .._cumLength = _cumLength?.map((l) => l * k).toList();
}

/// The inks of [a] and [b] for a line that is on its way from the one to the other.
///
/// One that has no corners leaves it to the other what they look like. They would
/// turn into something on the way that neither has.
(Ink, Ink) inksBetween(IconPiece a, IconPiece b) {
  final p = a.ink, q = b.ink;
  if (!p.stroke || !q.stroke || p.join == q.join) return (p, q);
  if (!b._hasCorners) return (p, q.withJoin(p.join));
  if (!a._hasCorners) return (p.withJoin(q.join), q);
  return (p, q);
}

/// The workings of a piece.
extension PieceInternals on IconPiece {
  /// How the piece is painted.
  Ink get ink => _ink;

  bool get _hasCorners => contours.any((c) => c.curve.hasCorners);

  /// What it is a piece of: the same object for all of a shape's.
  Object get shape => _shape ?? this;

  /// This piece in another place, moved [by] so much.
  IconPiece moved(Offset by) => _along((curve) => curve.moved(by));

  /// This piece after a quarter turn [about] a point.
  IconPiece turned(Offset about, {required bool isClockwise}) =>
      _along((curve) => curve.turned(about, isClockwise: isClockwise));

  IconPiece _along(Polybezier Function(Polybezier curve) move) => IconPiece._(
    <IconContour>[
      for (final c in contours) IconContour._(move(c.curve), c._sampleStep),
    ],
    _ink,
    _shape,
  );

  /// Paints the piece at [scale] times its size about [center], its line with
  /// it.
  void paintScaled(
    Canvas canvas,
    Paint pen,
    Offset center,
    double scale, {
    double alpha = 1,
  }) {
    final width = pen.strokeWidth;
    pen.strokeWidth = width * scale;
    paintThrough(canvas, PlaneView.scaled(center, scale), pen, alpha: alpha);
    pen.strokeWidth = width;
  }

  /// Paints the piece as seen through [view], its line at constant width.
  void paintThrough(
    Canvas canvas,
    PlaneView view,
    Paint pen, {
    double alpha = 1,
    double edge = 0,
  }) {
    if (!ink.fill) {
      return ink.line(
        canvas,
        pen,
        (path) => outline.curve.appendProjected(path, view),
        alpha: alpha * ink.opacity,
      );
    }
    final shape = scratchPath()..fillType = ink.fillType;
    for (final c in contours) {
      c.curve.appendProjected(shape, view);
    }
    ink.paint(canvas, shape, pen, alpha: alpha);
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
}
