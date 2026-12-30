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
  /// a detail perhaps. Empty if it is not.
  static List<(IconPiece, IconPiece)> find(
    List<IconPiece> from,
    List<IconPiece> to,
  ) => <(IconPiece, IconPiece)>[
    if (from.isNotEmpty && to.isNotEmpty)
      for (final (i, j) in IconCopy._(from, to)._best().pairs) (from[i], to[j]),
  ];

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
      if (fit == null || !fit.isAlike(_from[i], _to[j])) return;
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
        final other = _fits[i * m + j];
        if (other == null || other.offByAtLeast(scale, dx, dy) >= least) {
          continue;
        }
        final apart = other.offBy(scale, dx, dy);
        if (apart >= least) continue;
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
    return _Trail(found, travel / found.length);
  }
}

/// Which parts go the same way to become which, and the square of how far each of them
/// goes.
final class _Trail {
  const _Trail(this.pairs, this._travel);

  static const _Trail none = _Trail(<(int, int)>[], 0);

  final List<(int, int)> pairs;
  final double _travel;

  /// More of them are better, and then nearer ones.
  bool isBetterThan(_Trail other) {
    final more = pairs.length - other.pairs.length;
    return more != 0 ? more > 0 : _travel < 0.95 * other._travel;
  }
}

/// How a part of one icon would become one of another by nothing but moving and
/// changing its size.
final class _Fit {
  /// Lines that go through [_p] and [_q], step by step, or rings if [_isRing].
  _Fit._(this._p, this._q, {required bool isRing}) : _isRing = isRing {
    // The last point of a ring is the first again.
    final n = _n;
    for (var i = 0; i < n; i++) {
      final u = 2 * _fine * i;
      fromX += _p[u] / n;
      fromY += _p[u + 1] / n;
      toX += _q[u] / n;
      toY += _q[u + 1] / n;
    }
    for (var i = 0; i < n; i++) {
      final u = 2 * _fine * i;
      final ax = _p[u] - fromX, ay = _p[u + 1] - fromY;
      final bx = _q[u] - toX, by = _q[u + 1] - toY;
      _size += (ax * ax + ay * ay) / n;
      _other += (bx * bx + by * by) / n;
    }
  }

  /// Null if they are not even the same kind of thing.
  static _Fit? of(IconPiece a, IconPiece b) {
    final isRing = a.outline.isClosed && b.outline.isClosed;
    // A ring that gets small enough is a dot. A line is a line for as long as it is
    // longer than that.
    final (small, large) = a.length < b.length ? (a, b) : (b, a);
    final isLike =
        small.length < 1
            ? large.outline.isClosed || large.length < 2
            : a.outline.isClosed == b.outline.isClosed;
    if (!isLike ||
        a.ink.fill != b.ink.fill ||
        a.ink.stroke != b.ink.stroke ||
        a.ink.opacity != b.ink.opacity ||
        !Figure.of(a).isBuiltLike(Figure.of(b))) {
      return null;
    }
    return _Fit._(_pointsOf(a), _pointsOf(b), isRing: isRing);
  }

  /// How many steps along a line two are compared, and how many small ones each of these
  /// is made up of. Powers of two.
  static const int _around = 16, _fine = 4;

  static Float64List _pointsOf(IconPiece piece) =>
      _points[piece] ??= piece.outline.curve.roughSample(_around * _fine + 1);

  static final Expando<Float64List> _points = Expando<Float64List>('IconCopy');

  final Float64List _p, _q;
  final bool _isRing;

  /// How many points of either count.
  int get _n => _isRing ? _around : _around + 1;

  /// The middle of the one, and of the other.
  double fromX = 0, fromY = 0, toX = 0, toY = 0;

  /// The square of how large either is.
  double _size = 0, _other = 0;

  /// How much they agree in that, at the best. That takes a while to find out.
  late final double _both = () {
    var both = double.negativeInfinity;
    for (var way = -1; way < 2; way += 2) {
      var start = 0;
      var most = _agree(way, 0);
      void look(int k) {
        final sum = _agree(way, k);
        if (sum <= most) return;
        most = sum;
        start = k;
      }

      if (_isRing) {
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
    return both / _n;
  }();

  /// How well they agree one after the other, or the other way round, if a ring is taken
  /// to start [k] small steps further on.
  double _agree(int way, int k) {
    const all = _around * _fine;
    final n = _n;
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final at = _fine * (way > 0 ? i : n - 1 - i);
      final u = 2 * _fine * i, v = 2 * (_isRing ? (at + k) & (all - 1) : at);
      sum +=
          (_p[u] - fromX) * (_q[v] - toX) +
          (_p[u + 1] - fromY) * (_q[v + 1] - toY);
    }
    return sum;
  }

  static final Float64List _circle = Float64List.fromList(<double>[
    for (var i = 0; i <= _around * _fine; i++) ...<double>[
      math.cos(2 * math.pi * i / (_around * _fine)),
      math.sin(2 * math.pi * i / (_around * _fine)),
    ],
  ]);

  /// How far the ring that goes through [points] is from being a circle.
  static double _oddityOf(Float64List points) =>
      _oddities[points] ??= _Fit._(points, _circle, isRing: true)._unlike;

  static final Expando<double> _oddities = Expando<double>('IconCopy');

  /// Whether [a] and [b], which these are, are of one shape, and that is one that tells.
  bool isAlike(IconPiece a, IconPiece b) {
    if (_size < 1 || _other < 1 || scale < 0.3 || scale > 1 / 0.3) return false;
    // An eighth of its size is all it may be off by.
    if (_unlike > 1 / 64) return false;
    // Whatever is more or less round is like anything else that is.
    if (_isRing &&
        _unlike > 0.001 &&
        _unlike > math.max(_oddityOf(_p), _oddityOf(_q)) / 2) {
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

  /// The square of how far off the second is from where the first would be at [scale]
  /// and moved by [dx] and [dy], by the measure of the smaller one.
  double offBy(double scale, double dx, double dy) =>
      _offBy(scale, dx, dy, _both);

  /// The same if they were just alike, which is no more than it is.
  double offByAtLeast(double scale, double dx, double dy) =>
      _offBy(scale, dx, dy, math.sqrt(_size * _other));

  double _offBy(double scale, double dx, double dy, double both) {
    final x = scale * fromX + dx - toX, y = scale * fromY + dy - toY;
    final off =
        scale * scale * _size - 2 * scale * both + _other + x * x + y * y;
    return scale > 1 ? off / (scale * scale) : off;
  }
}
