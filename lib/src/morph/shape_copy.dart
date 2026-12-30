// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:typed_data';

import '../icon_contour.dart';
import 'shape_figure.dart';

/// Finds one icon in another as a whole, at another size or in another place: a
/// padlock in the same padlock with a frame around it.
final class IconCopy {
  IconCopy._(this._from, this._to)
    : _fits = List<_Fit?>.filled(_from.length * _to.length, null);

  /// Which of [from] is which of [to], if all of the one is there in the other, but for
  /// a detail perhaps. Empty if it is not.
  static List<(IconPiece, IconPiece)> find(
    List<IconPiece> from,
    List<IconPiece> to,
  ) {
    if (from.isEmpty || to.isEmpty) return const <(IconPiece, IconPiece)>[];
    return IconCopy._(from, to)._best();
  }

  final List<IconPiece> _from, _to;

  /// How each of the one lies to each of the other, by turns.
  final List<_Fit?> _fits;

  /// How far a part of a copy may be from where it belongs, by the measure of the
  /// smaller one. That is mostly drawn anew, with its corners as round as ever.
  static const double _near = 1.5;

  /// How much of an icon there has to be, by the length of its lines, if it is more
  /// than one part of it that is there.
  static const double _whole = 0.85;

  List<(IconPiece, IconPiece)> _best() {
    final n = _from.length, m = _to.length;
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < m; j++) {
        _fits[i * m + j] = _Fit.of(_from[i], _to[j]);
      }
    }
    // Whatever is there as a whole has its longest line there.
    final first = _longest(_from), second = _longest(_to);
    var best = _Trail.none;
    // If it is there twice, and one is as good as the other, neither is the one.
    var isTie = false;
    void look(int i, int j) {
      final fit = _fits[i * m + j];
      if (fit == null || !fit.isAlike) return;
      final trail = _follow(fit);
      final isLike = trail.pairs.length == best.pairs.length;
      if (trail.isBetterThan(best)) {
        best = trail;
        isTie = false;
      } else if (isLike && !best.isBetterThan(trail)) {
        isTie = isTie || !best.pairs.toSet().containsAll(trail.pairs);
      }
    }

    for (var j = 0; j < m; j++) {
      look(first, j);
    }
    for (var i = 0; i < n; i++) {
      look(i, second);
    }
    return <(IconPiece, IconPiece)>[
      if (!isTie)
        for (final (i, j) in best.pairs) (_from[i], _to[j]),
    ];
  }

  static int _longest(List<IconPiece> pieces) {
    var longest = 0;
    for (var i = 1; i < pieces.length; i++) {
      if (pieces[i].length > pieces[longest].length) longest = i;
    }
    return longest;
  }

  /// Which parts are where they would be if all went the way of [fit]. None if that is
  /// neither all of the one nor all of the other.
  _Trail _follow(_Fit fit) {
    final n = _from.length, m = _to.length;
    final scale = fit.scale;
    final dx = fit.toX - scale * fit.fromX, dy = fit.toY - scale * fit.fromY;
    final taken = List<bool>.filled(m, false);
    final found = <(int, int)>[];
    var here = 0.0, there = 0.0, off = 0.0, travel = 0.0;
    for (var i = 0; i < n; i++) {
      var at = -1;
      var least = _near * _near;
      for (var j = 0; j < m; j++) {
        if (taken[j]) continue;
        final apart = _fits[i * m + j]?.offBy(scale, dx, dy);
        if (apart == null || apart >= least) continue;
        least = apart;
        at = j;
      }
      if (at < 0) continue;
      taken[at] = true;
      found.add((i, at));
      here += _from[i].length;
      there += _to[at].length;
      off += least;
      travel += _fits[i * m + at]!.offBy(1, 0, 0);
    }
    double all(List<IconPiece> pieces) =>
        pieces.fold(0, (sum, piece) => sum + piece.length);
    final whole = found.length > 1 ? _whole : 0.99;
    return here >= whole * all(_from) || there >= whole * all(_to)
        ? _Trail(found, off / found.length, travel / found.length)
        : _Trail.none;
  }
}

/// Which parts go the same way to become which, how far off they are when they arrive,
/// and how far they go, both squared and for each of them.
final class _Trail {
  const _Trail(this.pairs, this._off, this._travel);

  static const _Trail none = _Trail(<(int, int)>[], 0, 0);

  final List<(int, int)> pairs;
  final double _off, _travel;

  /// More of them are better, then closer ones, and then nearer ones.
  bool isBetterThan(_Trail other) {
    final more = pairs.length - other.pairs.length;
    if (more != 0) return more > 0;
    if ((_off - other._off).abs() > 0.2) return _off < other._off;
    return _travel < 0.95 * other._travel;
  }
}

/// How a part of one icon would become one of another by nothing but moving and
/// changing its size.
final class _Fit {
  _Fit._(
    this.fromX,
    this.fromY,
    this.toX,
    this.toY,
    this._size,
    this._other,
    this._both,
    this._lengths,
  );

  /// Null if they are not even the same kind of thing.
  static _Fit? of(IconPiece a, IconPiece b) {
    // A ring that gets small enough is a dot.
    final isDot = a.length < 1 || b.length < 1;
    final isRing = a.outline.isClosed && b.outline.isClosed;
    if (!isRing && !isDot && a.outline.isClosed != b.outline.isClosed ||
        a.ink.fill != b.ink.fill ||
        a.ink.stroke != b.ink.stroke ||
        a.ink.opacity != b.ink.opacity ||
        !Figure.of(a).isBuiltLike(Figure.of(b))) {
      return null;
    }
    final p = _pointsOf(a), q = _pointsOf(b);
    // The last point of a ring is the first again.
    final n = isRing ? _around : _around + 1;
    var px = 0.0, py = 0.0, qx = 0.0, qy = 0.0;
    for (var i = 0; i < n; i++) {
      px += p[2 * i];
      py += p[2 * i + 1];
      qx += q[2 * i];
      qy += q[2 * i + 1];
    }
    px /= n;
    py /= n;
    qx /= n;
    qy /= n;
    var size = 0.0, other = 0.0;
    for (var i = 0; i < n; i++) {
      final ax = p[2 * i] - px, ay = p[2 * i + 1] - py;
      final bx = q[2 * i] - qx, by = q[2 * i + 1] - qy;
      size += ax * ax + ay * ay;
      other += bx * bx + by * by;
    }
    // Either way round, and a ring from wherever it was started.
    var both = double.negativeInfinity;
    for (var way = -1; way < 2; way += 2) {
      for (var k = 0; k < (isRing ? _around : 1); k++) {
        var sum = 0.0;
        for (var i = 0; i < n; i++) {
          final at = way > 0 ? i : n - 1 - i;
          final j = isRing ? (at + k) & (_around - 1) : at;
          sum +=
              (p[2 * i] - px) * (q[2 * j] - qx) +
              (p[2 * i + 1] - py) * (q[2 * j + 1] - qy);
        }
        both = math.max(both, sum);
      }
    }
    double lengthOf(IconPiece piece) =>
        piece.contours.fold(0, (sum, line) => sum + line.length);
    return _Fit._(
      px,
      py,
      qx,
      qy,
      size / n,
      other / n,
      both / n,
      lengthOf(b) / lengthOf(a),
    );
  }

  /// A power of two.
  static const int _around = 16;

  static Float64List _pointsOf(IconPiece piece) =>
      _points[piece] ??= piece.outline.curve.roughSample(_around + 1);

  static final Expando<Float64List> _points = Expando<Float64List>('IconCopy');

  /// The middle of the one, and of the other.
  final double fromX, fromY, toX, toY;

  /// The square of how large either is, and how much they agree in that.
  final double _size, _other, _both;

  /// How much longer the lines of the second are, those of its holes as well.
  final double _lengths;

  /// How large the second is to the first.
  double get scale => _both / _size;

  /// Whether the two are of one shape, and that is one that tells.
  bool get isAlike =>
      _size > 1 &&
      _other > 1 &&
      scale > 0.3 &&
      scale < 1 / 0.3 &&
      _lengths > 0.75 * scale &&
      _lengths < scale / 0.75 &&
      // An eighth of its size is all it may be off by.
      _other - _both * scale < _other / 64;

  /// The square of how far off the second is from where the first would be at [scale]
  /// and moved by [dx] and [dy], by the measure of the smaller one.
  double offBy(double scale, double dx, double dy) {
    final x = scale * fromX + dx - toX, y = scale * fromY + dy - toY;
    final off =
        scale * scale * _size - 2 * scale * _both + _other + x * x + y * y;
    return scale > 1 ? off / (scale * scale) : off;
  }
}
