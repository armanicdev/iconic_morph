// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:ui';

import '../icon_contour.dart';
import '../polybezier.dart';
import 'shape_ink.dart';

/// Solids that are in both icons, but a little to the side in one of them: a padlock
/// that makes room for its open shackle.
final class IconShift {
  IconShift._(this._goes, this.by, this.parts);

  /// How far [goes] have to move, all of them together, for most of their edges to lie
  /// on those of [comes]. Null if there is no such way, or it is a long one, or if there
  /// are two and one is as good as the other.
  static IconShift? find(
    List<IconPiece> goes,
    List<IconPiece> comes,
    (double, double) pens,
  ) {
    if (goes.isEmpty || comes.isEmpty) return null;
    final there = InkMap.ofAll(comes, pens.$2);
    IconShift? best;
    var most = 0.0, isTie = false;
    for (final way in _Way.among(goes, comes).take(_looks)) {
      final by = Offset(way.x, way.y);
      final parts = <IconPiece>[for (final part in goes) part.moved(by)];
      final here = InkMap.ofAll(parts, pens.$1);
      final shared = here.edgeSharedWith(there) + there.edgeSharedWith(here);
      if (shared <= 1) continue;
      // Much of an arrow lies on itself however far it goes the way it points. And most
      // of a padlock is its body, however long the edges of the shackle are.
      final score =
          shared +
          way.share +
          here.sharedWith(there) / math.min(here.area, there.area);
      if (score > 0.98 * most) {
        isTie = score < 1.02 * most && (by - best!.by).distance > 3;
      }
      if (score <= most) continue;
      most = score;
      best = IconShift._(goes, by, parts);
    }
    return isTie ? null : best;
  }

  /// How many ways are looked at. The right one is mostly the first.
  static const int _looks = 4;

  final List<IconPiece> _goes;
  final Offset by;

  /// All that goes, where it has got to by then.
  final List<IconPiece> parts;

  /// What one of [parts] was when it set out.
  IconPiece originOf(IconPiece part) => _goes[parts.indexOf(part)];
}

/// One that some of the edges would go, and how much of them would.
final class _Way {
  _Way(this.x, this.y);

  final double x, y;

  /// How much of the edges is the same if they do.
  double share = 0;

  /// All that a part of the edges speaks for, the most likely one first.
  static List<_Way> among(List<IconPiece> goes, List<IconPiece> comes) {
    final here = _Stretch.of(goes), there = _Stretch.of(comes);
    if (here.length * there.length > _multitude) return const <_Way>[];
    double all(List<_Stretch> edges) =>
        edges.fold(0, (sum, edge) => sum + edge.length);
    final most = math.min(all(here), all(there));
    final ways = <_Way>[];
    for (final a in here) {
      for (final b in there) {
        if (!a.isLike(b)) continue;
        final x = b.x - a.x, y = b.y - a.y;
        if (x * x + y * y > _far * _far) continue;
        var i = 0;
        while (i < ways.length && !ways[i]._isNear(x, y)) {
          i++;
        }
        if (i == ways.length) ways.add(_Way(x, y));
        ways[i].share += a.length / most;
      }
    }
    return ways
      ..removeWhere((way) => way._isNear(0, 0))
      ..sort((a, b) => b.share.compareTo(a.share));
  }

  /// A quarter of the icon.
  static const double _far = 6;

  /// More pairs of stretches than any icon comes to that is not a mosaic.
  static const int _multitude = 10000;

  bool _isNear(double x, double y) =>
      (this.x - x).abs() < 0.1 && (this.y - y).abs() < 0.1;
}

/// A piece of an edge, from its left end to its right one.
final class _Stretch {
  factory _Stretch(Polybezier curve, int k) {
    final xy = curve.xy, i = 6 * k;
    final x0 = xy[i], y0 = xy[i + 1], x3 = xy[i + 6], y3 = xy[i + 7];
    final length = curve.lengths[k + 1] - curve.lengths[k];
    final wide = x3 - x0, high = y3 - y0;
    // An edge runs whichever way it was drawn.
    if (wide < -0.01 || wide < 0.01 && high < 0) {
      return _Stretch._(length, x3, y3, <double>[
        xy[i + 4] - x3,
        xy[i + 5] - y3,
        xy[i + 2] - x3,
        xy[i + 3] - y3,
        -wide,
        -high,
      ]);
    }
    return _Stretch._(length, x0, y0, <double>[
      xy[i + 2] - x0,
      xy[i + 3] - y0,
      xy[i + 4] - x0,
      xy[i + 5] - y0,
      wide,
      high,
    ]);
  }

  _Stretch._(this.length, this.x, this.y, this._way);

  static List<_Stretch> of(List<IconPiece> parts) => <_Stretch>[
    for (final part in parts)
      for (final line in part.contours)
        for (var k = 0; k < line.curve.segments; k++)
          if (line.curve.lengths[k + 1] - line.curve.lengths[k] > 0.2)
            _Stretch(line.curve, k),
  ];

  final double length, x, y;

  /// Its handles and its other end, seen from here.
  final List<double> _way;

  bool isLike(_Stretch other) {
    if ((length - other.length).abs() > 0.1) return false;
    for (var i = 0; i < 6; i++) {
      if ((_way[i] - other._way[i]).abs() > 0.1) return false;
    }
    return true;
  }
}
