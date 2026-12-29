import 'dart:math' as math;
import 'dart:ui';

import '../icon_contour.dart';
import '../icon_geometry.dart';

/// Geometry helpers for effects and morphs of your own: resampling a line,
/// cutting a stretch out of it, lining one up with another.
abstract final class PathMorph {
  /// [n] points along [pts], spaced evenly by arc length with both ends
  /// included. [cum] is the running length at each of [pts].
  static List<Offset> resamplePolyline(
    List<Offset> pts,
    List<double> cum,
    int n,
  ) {
    final total = cum.isEmpty ? 0.0 : cum.last;
    if (pts.length < 2 || total <= 0 || n < 2) {
      return List<Offset>.filled(n, pts.isEmpty ? Offset.zero : pts.first);
    }
    final out = <Offset>[];
    var seg = 1;
    for (var i = 0; i < n; i++) {
      final d = total * i / (n - 1);
      while (seg < cum.length - 1 && cum[seg] < d) {
        seg++;
      }
      final span = cum[seg] - cum[seg - 1];
      final f = span <= 0 ? 0.0 : ((d - cum[seg - 1]) / span).clamp(0.0, 1.0);
      out.add(Offset.lerp(pts[seg - 1], pts[seg], f)!);
    }
    return out;
  }

  /// [n] points along contour [c], spaced evenly by arc length with both ends
  /// included.
  static List<Offset> resampleContour(IconContour c, int n) {
    final xy = c.curve.sample(n);
    return <Offset>[
      for (var i = 0; i < n; i++) Offset(xy[2 * i], xy[2 * i + 1]),
    ];
  }

  /// A whole icon as one string of [n] points: contour after contour, sharing
  /// the points out by length. Drawn as a single line it looks like the icon
  /// unravelled into a thread.
  static List<Offset> flatten(IconGeometry g, int n) {
    final contours = g.contours;
    if (contours.isEmpty) return List<Offset>.filled(n, Offset.zero);
    final out = <Offset>[];
    var at = 0;
    var start = 0.0;
    for (var i = 0; i < n; i++) {
      final d = n < 2 ? 0.0 : g.totalLength * i / (n - 1);
      while (at < contours.length - 1 && d > start + contours[at].length) {
        start += contours[at++].length;
      }
      out.add(contours[at].pointAt(d - start));
    }
    return out;
  }

  /// [dst] as it is or reversed, whichever its points reach from [src] by the
  /// shorter way, so a blend between them settles rather than scrambles. The
  /// two must be equally long.
  static List<Offset> alignTo(List<Offset> src, List<Offset> dst) {
    if (src.length != dst.length) return dst;
    var there = 0.0, back = 0.0;
    for (var i = 0; i < src.length; i++) {
      there += (src[i] - dst[i]).distance;
      back += (src[i] - dst[dst.length - 1 - i]).distance;
    }
    return there <= back ? dst : dst.reversed.toList();
  }

  /// The first [fraction] of contour [c], 0..1: a pen part way through drawing
  /// it. The whole of a closed contour is closed.
  static Path trimmedContour(IconContour c, double fraction) =>
      trimmedRange(c, 0, fraction);

  /// The stretch of contour [c] between the fractions [from] and [to] of its
  /// length, cut exactly at both ends.
  ///
  /// Raising [to] draws the contour on, lowering it draws the contour back off
  /// the way it came, and raising [from] erases it from its start.
  static Path trimmedRange(IconContour c, double from, double to) {
    final path = Path();
    c.appendRange(path, from * c.length, to * c.length);
    return path;
  }

  /// The mean of [pts].
  static Offset centroid(List<Offset> pts) {
    if (pts.isEmpty) return Offset.zero;
    var x = 0.0, y = 0.0;
    for (final p in pts) {
      x += p.dx;
      y += p.dy;
    }
    return Offset(x / pts.length, y / pts.length);
  }

  /// A repeatable pseudo-random number in 0..1 for index [i], for motion that
  /// should look scattered and still come out the same every time.
  static double hash01(int i) {
    final x = math.sin(i * 12.9898 + 78.233) * 43758.5453;
    return x - x.floorToDouble();
  }
}
