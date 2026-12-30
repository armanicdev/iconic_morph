import 'dart:math' as math;

import '../icon_contour.dart';
import '../ink.dart';
import 'shape_blend.dart';

/// How alike a part of one icon is to a part of another.
enum Likeness {
  /// Not the same drawing.
  none,

  /// The same, but for a difference small enough to pass over.
  near,

  /// The same to the last digit that shows.
  same;

  /// That of two pieces, give or take [tolerance].
  static Likeness of(IconPiece a, IconPiece b, double tolerance) {
    if (a.contours.length != b.contours.length ||
        !areInkedAlike(a.ink, b.ink)) {
      return none;
    }
    var least = same;
    final left = List<IconContour>.of(b.contours);
    for (final c in a.contours) {
      var likest = none;
      var at = 0;
      for (var i = 0; i < left.length; i++) {
        final likeness = _ofLines(c, left[i], tolerance);
        if (likeness.index <= likest.index) continue;
        likest = likeness;
        at = i;
      }
      if (likest == none) return none;
      if (likest == near) least = near;
      left.removeAt(at);
    }
    return least;
  }

  static Likeness _ofLines(IconContour a, IconContour b, double tolerance) {
    final p = a.bounds, q = b.bounds;
    if (a.isClosed != b.isClosed ||
        (p.left - q.left).abs() > tolerance ||
        (p.top - q.top).abs() > tolerance ||
        (p.right - q.right).abs() > tolerance ||
        (p.bottom - q.bottom).abs() > tolerance) {
      return none;
    }
    final (c, d) = LineBlend.align(a.curve, b.curve);
    if (c.isNear(d, math.min(rounding, tolerance))) return same;
    const probe = 24;
    final x = c.roughSample(probe), y = d.roughSample(probe);
    for (var i = 0; i < probe; i++) {
      final dx = x[2 * i] - y[2 * i], dy = x[2 * i + 1] - y[2 * i + 1];
      if (dx * dx + dy * dy > tolerance * tolerance) return none;
    }
    return near;
  }
}

/// Whether two parts are inked alike, down to the [ends] of their lines if those
/// matter.
bool areInkedAlike(Ink a, Ink b, {bool ends = true}) =>
    a.fill == b.fill &&
    a.stroke == b.stroke &&
    a.opacity == b.opacity &&
    (!a.fill || a.evenOdd == b.evenOdd) &&
    (!a.stroke ||
        (!ends || a.cap == b.cap) &&
            a.join == b.join &&
            (a.weight - b.weight).abs() <= 0.05);
