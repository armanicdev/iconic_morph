// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../icon_contour.dart';
import '../polybezier.dart';

/// A part as a shape: its edge, the holes in it, and whatever else it has, each
/// running the way that makes it what it is.
final class Figure {
  Figure._(this.edge, this.holes, this.others);

  factory Figure.of(IconPiece piece) => _made[piece] ??= Figure._read(piece);

  factory Figure._read(IconPiece piece) {
    final edge = piece.outline;
    // Which way things run is what makes a hole a hole, so they are all set
    // running the right way first and never turned round after that.
    final turned = edge.curve.doubleArea < 0;
    Polybezier facing(Polybezier c, {required bool back}) =>
        back ? c.reversed() : c;
    final holes = <Polybezier>[], others = <Polybezier>[];
    for (final c in piece.contours) {
      if (identical(c, edge)) continue;
      final runsBack = c.curve.doubleArea < 0;
      final isHole =
          (piece.ink.evenOdd || runsBack != turned) && _isIn(c, edge);
      if (isHole) {
        holes.add(facing(c.curve, back: !runsBack));
      } else {
        // Under this rule it makes no difference which way it runs, until it
        // meets a shape under the other one.
        final back = piece.ink.evenOdd ? runsBack : turned;
        others.add(facing(c.curve, back: back));
      }
    }
    return Figure._(facing(edge.curve, back: turned), holes, others);
  }

  /// A line as the shape that goes there and back along it, which has nothing in
  /// it. It takes the pen to show, and then it looks like the line.
  factory Figure.thread(IconPiece line) {
    final curve = line.outline.curve;
    if (!curve.isClosed) {
      return Figure._(
        curve.thereAndBack,
        const <Polybezier>[],
        const <Polybezier>[],
      );
    }
    final back = curve.reversed();
    final (edge, hole) = curve.doubleArea < 0 ? (back, curve) : (curve, back);
    return Figure._(edge, <Polybezier>[hole], const <Polybezier>[]);
  }

  static final Expando<Figure> _made = Expando<Figure>('Figure');

  final Polybezier edge;
  final List<Polybezier> holes, others;

  /// Whether it is put together from shapes that lie across each other, as if from
  /// strips of paper. Then what is taken for its edge is only one of them.
  bool get isPatched => others.isNotEmpty;

  late final Rect _box = others.fold(
    edge.bounds,
    (box, c) => box.expandToInclude(c.bounds),
  );

  static bool _isIn(IconContour inner, IconContour outer) {
    const probes = 8;
    final xy = inner.curve.roughSample(probes + 1);
    for (var i = 0; i < probes; i++) {
      if (!outer.curve.encloses(xy[2 * i], xy[2 * i + 1])) return false;
    }
    return true;
  }

  /// Where in [other] the place is that [at] is in this.
  Offset carry(Offset at, Figure other) {
    final from = _box, to = other._box;
    double part(double at, double from, double width) =>
        width > 0 ? (at - from) / width : 0.5;
    return Offset(
      to.left + to.width * part(at.dx, from.left, from.width),
      to.top + to.height * part(at.dy, from.top, from.height),
    );
  }

  /// Whether this is no wider than a line, so that it may well be the silhouette of
  /// [line], the way that is drawn.
  bool isSilhouetteOf(IconPiece line) {
    final ink = line.ink, curve = line.outline.curve, ring = curve.isClosed;
    if (ink.fill ||
        ink.join != StrokeJoin.round ||
        // Only then does the shape turn at its ends the way the line stops.
        !ring && ink.cap != StrokeCap.round ||
        isPatched ||
        holes.length != (ring ? 1 : 0)) {
      return false;
    }
    final hole = ring ? holes.single.doubleArea.abs() : 0.0;
    // A straight one makes a bar, which may well be a good deal bolder.
    final widest = curve.segments == 1 ? 4.5 : 3;
    return (edge.doubleArea.abs() - hole) / 2 < widest * line.length;
  }
}

/// Tells what a solid is drawn over.
///
/// The solid form of an icon keeps to the edges of the one in outline, and what is
/// a line in both is a thin shape in it. None of that has to move for the one to
/// become the other.
abstract final class Under {
  /// How much of its edge a solid shares with what is under it, at the least. Any
  /// less, and it is another shape that happens to cover that.
  static const double _some = 0.25;

  /// The same for a single ring, which could just as well turn into another shape.
  static const double _most = 0.6;

  /// Those of [parts] that lie under [solid], give or take [tolerance], their lines
  /// being [pen] units wide. There are none unless its edge follows them.
  ///
  /// A solid only counts if it or the one over it is patched. Two of a piece have an
  /// edge each, and holes, and can do better than dissolve.
  static List<IconPiece> of(
    IconPiece solid,
    List<IconPiece> parts, {
    required double pen,
    required double tolerance,
  }) {
    if (!solid.isFill || solid.opacity < 1) return const <IconPiece>[];
    final box = solid.bounds.inflate(tolerance);
    final isPatched = Figure.of(solid).isPatched;
    double half(IconPiece part) =>
        part.ink.stroke ? pen * part.ink.weight / 2 : 0;
    final under = <IconPiece>[
      for (final part in parts)
        if (part.opacity >= 1 &&
            box.contains(part.bounds.topLeft) &&
            box.contains(part.bounds.bottomRight) &&
            (!part.ink.fill || isPatched || Figure.of(part).isPatched) &&
            _holds(solid, part, half(part), tolerance))
          part,
    ];
    if (under.isEmpty) return under;

    // Few get here, so this may take its time.
    final rim = isPatched ? _rimOfPatches(solid) : _chordsOf(solid);
    late final along = <double>[
      if (isPatched)
        ..._middlesOf(rim)
      else
        for (final c in solid.contours) ..._pointsOn(c.curve),
    ];
    under.removeWhere((part) {
      // A sheet has its edges in a frame of the same size, but there is more to it:
      // an inner edge of the frame runs across it.
      if (part.ink.fill) return _isCrossed(part, along, tolerance);
      final depth = half(part) - tolerance;
      return _probes(
        part,
        half(part),
      ).any((at) => _distance(rim, at.$1, at.$2) < depth);
    });
    if (under.isEmpty) return under;

    final edge = isPatched ? _middlesOf(rim) : _pointsOn(solid.outline.curve);
    var shared = 0;
    for (var i = 0; i < edge.length; i += 2) {
      final isShared = under.any(
        (part) =>
            _distance(_chordsOf(part), edge[i], edge[i + 1]) <=
            half(part) + tolerance,
      );
      if (isShared) shared++;
    }
    final isRing =
        under.length == 1 &&
        !under.single.ink.fill &&
        under.single.outline.isClosed;
    final least = isRing ? _most : _some;
    return 2 * shared < least * edge.length ? const <IconPiece>[] : under;
  }

  /// The points of [part] that have to be under what covers it, a part that reaches
  /// [half] of its width to either side of them.
  static Iterable<(double, double)> _probes(IconPiece part, double half) sync* {
    for (final contour in part.contours) {
      final curve = contour.curve;
      final points = _pointsOn(curve);
      final n = points.length ~/ 2;
      // A line that is cut off square ends at the edge, not half a width inside.
      final isCut =
          half > 0 && !curve.isClosed && part.ink.cap != StrokeCap.round;
      final skip = isCut ? (half * (n - 1) / curve.length).ceil() : 0;
      for (var i = skip; i < n - skip; i++) {
        yield (points[2 * i], points[2 * i + 1]);
      }
    }
  }

  /// Whether there is [solid] wherever there is [part], but for what sticks out by
  /// no more than [tolerance]. Quick to tell in most cases that there is not.
  static bool _holds(
    IconPiece solid,
    IconPiece part,
    double half,
    double tolerance,
  ) {
    final probes = _probes(part, half), slack = tolerance - half;
    return probes.isNotEmpty &&
        probes.every(
          (at) =>
              _isInked(solid, at.$1, at.$2) ||
              slack >= 0 && _distance(_chordsOf(solid), at.$1, at.$2) <= slack,
        );
  }

  /// Whether any of [points] is well inside [part].
  static bool _isCrossed(
    IconPiece part,
    List<double> points,
    double tolerance,
  ) {
    for (var i = 0; i < points.length; i += 2) {
      final x = points[i], y = points[i + 1];
      if (_isInked(part, x, y) &&
          _distance(_chordsOf(part), x, y) > tolerance) {
        return true;
      }
    }
    return false;
  }

  static bool _isInked(IconPiece solid, double x, double y) {
    var winding = 0;
    for (final c in solid.contours) {
      winding += c.curve.windingAt(x, y);
    }
    return solid.ink.evenOdd ? winding.isOdd : winding != 0;
  }

  // ── chords, as four numbers each ──────────────────────────────────────────

  static double _distance(Float64List chords, double x, double y) {
    var best = double.infinity;
    for (var i = 0; i < chords.length; i += 4) {
      final ax = chords[i], ay = chords[i + 1];
      final dx = chords[i + 2] - ax, dy = chords[i + 3] - ay;
      final l2 = dx * dx + dy * dy;
      final t =
          l2 > 0 ? (((x - ax) * dx + (y - ay) * dy) / l2).clamp(0.0, 1.0) : 0.0;
      final ex = x - ax - dx * t, ey = y - ay - dy * t;
      best = math.min(best, ex * ex + ey * ey);
    }
    return math.sqrt(best);
  }

  static Float64List _middlesOf(Float64List chords) =>
      Float64List.fromList(<double>[
        for (var i = 0; i < chords.length; i += 4) ...<double>[
          (chords[i] + chords[i + 2]) / 2,
          (chords[i + 1] + chords[i + 3]) / 2,
        ],
      ]);

  /// The contours of [piece], as near as anyone could tell.
  static Float64List _chordsOf(IconPiece piece) =>
      _chords[piece] ??= _strung(<Float64List>[
        for (final c in piece.contours) c.curve.flattened(0.02),
      ]);

  static Float64List _strung(List<Float64List> lines) =>
      Float64List.fromList(<double>[
        for (final points in lines)
          for (var i = 2; i < points.length; i += 2)
            ...points.getRange(i - 2, i + 2),
      ]);

  /// What there is to see of the edges of a patched [solid]: not where one patch
  /// lies over that of another.
  static Float64List _rimOfPatches(IconPiece solid) {
    final all = _strung(<Float64List>[
      for (final c in solid.contours)
        c.curve.roughSample((2 * c.length).clamp(8, 400).ceil() + 1),
    ]);
    const aside = 0.05;
    final out = <double>[];
    for (var i = 0; i < all.length; i += 4) {
      final dx = all[i + 2] - all[i], dy = all[i + 3] - all[i + 1];
      final length = math.sqrt(dx * dx + dy * dy);
      if (length == 0) continue;
      final x = (all[i] + all[i + 2]) / 2, y = (all[i + 1] + all[i + 3]) / 2;
      final nx = -dy / length * aside, ny = dx / length * aside;
      if (_isInked(solid, x + nx, y + ny) != _isInked(solid, x - nx, y - ny)) {
        out.addAll(all.getRange(i, i + 4));
      }
    }
    return Float64List.fromList(out);
  }

  /// A point for about every unit of [curve].
  static Float64List _pointsOn(Polybezier curve) =>
      curve.roughSample(curve.length.clamp(4, 200).ceil() + 1);

  static final Expando<Float64List> _chords = Expando<Float64List>('Under');
}
