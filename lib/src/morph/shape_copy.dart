// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../icon_contour.dart';
import 'shape_figure.dart';

/// Finds one icon in another as a whole, at another size or in another place: a
/// padlock in the same padlock with a frame around it.
final class IconCopy {
  IconCopy._(this._from, this._to)
    : _fits = List<_Fit?>.filled(_from.length * _to.length, null);

  /// Which of [from] is which of [to], if all of the one is there in the other, but for
  /// a detail perhaps. Empty if it is not, or if it is no [further] off than that.
  static List<(IconPiece, IconPiece)> find(
    List<IconPiece> from,
    List<IconPiece> to, {
    double further = 0,
  }) {
    if (from.isEmpty || to.isEmpty) return const <(IconPiece, IconPiece)>[];
    final best = IconCopy._(from, to)._best();
    return <(IconPiece, IconPiece)>[
      if (best._travel >= further * further)
        for (final (i, j) in best.pairs) (from[i], to[j]),
    ];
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

  _Trail _best() {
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
      if (trail.pairs.length == 1 && _isFrame(i, j, fit.scale)) return;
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
    return isTie ? _Trail.none : best;
  }

  /// Whether one of the two is a frame around all that the other icon has not got. That
  /// is not the icon again, however like it is: the square in a square is the small one.
  bool _isFrame(int i, int j, double scale) {
    final (frame, all) = scale > 1 ? (_to[j], _to) : (_from[i], _from);
    if (math.max(scale, 1 / scale) < 1.2) return false;
    final box = frame.bounds;
    bool isIn(Rect inner) =>
        inner.left > box.left &&
        inner.top > box.top &&
        inner.right < box.right &&
        inner.bottom < box.bottom;
    return all.length > 1 &&
        all.every((part) => identical(part, frame) || isIn(part.bounds));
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
    var here = 0.0, there = 0.0, travel = 0.0;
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
      travel += _fits[i * m + at]!.offBy(1, 0, 0);
    }
    double all(List<IconPiece> pieces) =>
        pieces.fold(0, (sum, piece) => sum + piece.length);
    final whole = found.length > 1 ? _whole : 0.99;
    if (here < whole * all(_from) && there < whole * all(_to)) {
      return _Trail.none;
    }
    final together = _Fit.ofAll(<_Fit>[
      for (final (i, j) in found) _fits[i * m + j]!,
    ]);
    return _Trail(found, together.rest, travel / found.length);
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
/// changing its size, or how several would.
final class _Fit {
  _Fit._(
    this.fromX,
    this.fromY,
    this.toX,
    this.toY,
    this._size,
    this._other,
    this._both, {
    this.isAlike = true,
  });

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
    final fit = _Fit._between(_pointsOf(a), _pointsOf(b), isRing: isRing);
    return _Fit._(
      fit.fromX,
      fit.fromY,
      fit.toX,
      fit.toY,
      fit._size,
      fit._other,
      fit._both,
      isAlike: fit._isAlike(a, b, isRing: isRing),
    );
  }

  /// Lines that go through [p] and [q], step by step, or rings if [isRing].
  factory _Fit._between(Float64List p, Float64List q, {required bool isRing}) {
    // The last point of a ring is the first again.
    final n = isRing ? _around : _around + 1;
    var px = 0.0, py = 0.0, qx = 0.0, qy = 0.0;
    for (var i = 0; i < n; i++) {
      final u = 2 * _fine * i;
      px += p[u];
      py += p[u + 1];
      qx += q[u];
      qy += q[u + 1];
    }
    px /= n;
    py /= n;
    qx /= n;
    qy /= n;
    var size = 0.0, other = 0.0;
    for (var i = 0; i < n; i++) {
      final u = 2 * _fine * i;
      final ax = p[u] - px, ay = p[u + 1] - py;
      final bx = q[u] - qx, by = q[u + 1] - qy;
      size += ax * ax + ay * ay;
      other += bx * bx + by * by;
    }

    // How well they agree one after the other, or the other way round, if a ring is
    // taken to start [k] small steps further on.
    double agree(int way, int k) {
      const all = _around * _fine;
      var sum = 0.0;
      for (var i = 0; i < n; i++) {
        final at = _fine * (way > 0 ? i : n - 1 - i);
        final u = 2 * _fine * i, v = 2 * (isRing ? (at + k) & (all - 1) : at);
        sum += (p[u] - px) * (q[v] - qx) + (p[u + 1] - py) * (q[v + 1] - qy);
      }
      return sum;
    }

    var both = double.negativeInfinity;
    for (var way = -1; way < 2; way += 2) {
      var start = 0;
      var most = agree(way, 0);
      void look(int k) {
        final sum = agree(way, k);
        if (sum <= most) return;
        most = sum;
        start = k;
      }

      if (isRing) {
        for (var k = 1; k < _around; k++) {
          look(k * _fine);
        }
        // It may have been started anywhere between two of the points.
        final near = start;
        for (var k = 1 - _fine; k < _fine; k++) {
          if (k != 0) look(near + k);
        }
      }
      both = math.max(both, most);
    }
    return _Fit._(px, py, qx, qy, size / n, other / n, both / n);
  }

  /// How they would all go the same way.
  factory _Fit.ofAll(List<_Fit> fits) {
    final n = fits.length;
    var px = 0.0, py = 0.0, qx = 0.0, qy = 0.0;
    for (final fit in fits) {
      px += fit.fromX / n;
      py += fit.fromY / n;
      qx += fit.toX / n;
      qy += fit.toY / n;
    }
    var size = 0.0, other = 0.0, both = 0.0;
    for (final fit in fits) {
      final ax = fit.fromX - px, ay = fit.fromY - py;
      final bx = fit.toX - qx, by = fit.toY - qy;
      size += (fit._size + ax * ax + ay * ay) / n;
      other += (fit._other + bx * bx + by * by) / n;
      both += (fit._both + ax * bx + ay * by) / n;
    }
    return _Fit._(px, py, qx, qy, size, other, both);
  }

  /// How many steps along a line two are compared, and how many small ones each of these
  /// is made up of. Powers of two.
  static const int _around = 16, _fine = 4;

  static Float64List _pointsOf(IconPiece piece) =>
      _points[piece] ??= piece.outline.curve.roughSample(_around * _fine + 1);

  static final Expando<Float64List> _points = Expando<Float64List>('IconCopy');

  static final Float64List _circle = Float64List.fromList(<double>[
    for (var i = 0; i <= _around * _fine; i++) ...<double>[
      math.cos(2 * math.pi * i / (_around * _fine)),
      math.sin(2 * math.pi * i / (_around * _fine)),
    ],
  ]);

  /// How far a ring is from being a circle.
  static double _oddityOf(IconPiece ring) =>
      _oddities[ring] ??=
          _Fit._between(_pointsOf(ring), _circle, isRing: true)._unlike;

  static final Expando<double> _oddities = Expando<double>('IconCopy');

  /// The middle of the one, and of the other.
  final double fromX, fromY, toX, toY;

  /// The square of how large either is, and how much they agree in that.
  final double _size, _other, _both;

  /// Whether the two are of one shape, and that is one that tells.
  final bool isAlike;

  bool _isAlike(IconPiece a, IconPiece b, {required bool isRing}) {
    if (_size < 1 || _other < 1 || scale < 0.3 || scale > 1 / 0.3) return false;
    // An eighth of its size is all it may be off by.
    if (_unlike > 1 / 64) return false;
    // Whatever is more or less round is like anything else that is.
    if (isRing &&
        _unlike > 0.001 &&
        _unlike > math.max(_oddityOf(a), _oddityOf(b)) / 2) {
      return false;
    }
    double lengthOf(IconPiece piece) =>
        piece.contours.fold(0, (sum, line) => sum + line.length);
    final longer = lengthOf(b) / lengthOf(a);
    return longer > 0.75 * scale && longer < scale / 0.75;
  }

  /// How large the second is to the first.
  double get scale => _both / _size;

  /// What is left of the difference if they are as large as each other, from none to
  /// all of it.
  double get _unlike => 1 - _both * _both / (_size * _other);

  /// The square of how far off they still are when one has become the other as well as
  /// it can, by the measure of the smaller one.
  double get rest => math.min(_size, _other) * _unlike;

  /// The square of how far off the second is from where the first would be at [scale]
  /// and moved by [dx] and [dy], by the measure of the smaller one.
  double offBy(double scale, double dx, double dy) {
    final x = scale * fromX + dx - toX, y = scale * fromY + dy - toY;
    final off =
        scale * scale * _size - 2 * scale * _both + _other + x * x + y * y;
    return scale > 1 ? off / (scale * scale) : off;
  }
}
