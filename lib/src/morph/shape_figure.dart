// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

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

  /// Whether it is put together from as much as [other], and in the same way.
  bool isBuiltLike(Figure other) =>
      holes.length == other.holes.length &&
      others.length == other.others.length;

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
