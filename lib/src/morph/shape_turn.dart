// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:ui';

import '../icon_contour.dart';
import '../icon_geometry.dart';
import 'likeness.dart';

/// What makes one icon of another that is the same but for a quarter turn: of an arrow
/// that points to the right one that points down.
final class IconTurn {
  IconTurn._(this.about, this.parts, {required this.isClockwise});

  /// The turn that makes [comes] of [goes], give or take [tolerance]. Null if it takes
  /// more than that, or less: a knob only has to move.
  static IconTurn? find(
    List<IconPiece> goes,
    List<IconPiece> comes,
    double tolerance,
  ) {
    if (goes.isEmpty || goes.length != comes.length) return null;
    final (from, length) = _middleOf(goes);
    final (to, other) = _middleOf(comes);
    final way = to - from;
    if ((length - other).abs() > 0.05 * length || !way.isFinite) return null;

    /// Which of [comes] each of [goes] is after such a [move].
    List<(IconPiece, IconPiece, IconPiece)>? match(
      IconPiece Function(IconPiece part) move,
    ) {
      final left = List<IconPiece>.of(comes);
      final parts = <(IconPiece, IconPiece, IconPiece)>[];
      for (final part in goes) {
        final there = move(part);
        final at = left.indexWhere(
          (b) => Likeness.of(there, b, tolerance) != Likeness.none,
        );
        if (at < 0) return null;
        parts.add((part, there, left.removeAt(at)));
      }
      return parts;
    }

    // From the left it gets to the top by either way, about one point or another. It is
    // the one closer to the middle of the icon, or else the way a clock goes.
    const middle = Offset(IconGeometry.grid / 2, IconGeometry.grid / 2);
    IconTurn? best;
    for (final isClockwise in const <bool>[true, false]) {
      final about = _pivot(from, to, isClockwise: isClockwise);
      if (best != null &&
          (about - middle).distance > (best.about - middle).distance - 0.01) {
        continue;
      }
      final parts = match(
        (part) => part.turned(about, isClockwise: isClockwise),
      );
      if (parts == null) continue;
      best = IconTurn._(about, parts, isClockwise: isClockwise);
    }
    return best == null || match((part) => part.moved(way)) != null
        ? null
        : best;
  }

  /// The one point that stays where it is.
  final Offset about;

  final bool isClockwise;

  /// Each part, that part once it has turned, and the one it has become by then.
  final List<(IconPiece, IconPiece, IconPiece)> parts;

  /// Puts [canvas] to where it has to be for what is drawn as it will be in the end to
  /// come out as it is [u] of the way there.
  void lay(Canvas canvas, double u) =>
      canvas
        ..translate(about.dx, about.dy)
        ..rotate((isClockwise ? 1 : -1) * math.pi / 2 * (u - 1))
        ..translate(-about.dx, -about.dy);

  /// Where [p] was before it turned.
  Offset before(Offset p) {
    final way = p - about;
    return about +
        (isClockwise ? Offset(way.dy, -way.dx) : Offset(-way.dy, way.dx));
  }

  static (Offset, double) _middleOf(List<IconPiece> parts) {
    var sum = Offset.zero;
    var length = 0.0;
    for (final part in parts) {
      sum += part.centroid * part.length;
      length += part.length;
    }
    return (length > 0 ? sum / length : parts.first.centroid, length);
  }

  /// What to turn [a] about for it to get to [b].
  static Offset _pivot(Offset a, Offset b, {required bool isClockwise}) {
    final way = (b - a) / 2;
    return (a + b) / 2 +
        (isClockwise ? Offset(-way.dy, way.dx) : Offset(way.dy, -way.dx));
  }
}
