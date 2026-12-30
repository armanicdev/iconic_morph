// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../icon_contour.dart';
import '../polybezier.dart';

/// What two files may well be apart over the same drawing, in viewBox units. It is
/// too little to be seen.
const double rounding = 0.02;

/// Two contours cut into matching segments, so that blending them is blending
/// one list of numbers into another.
///
/// Each end of the blend is the contour itself, curve for curve, rather than a
/// sampled likeness of it. A morph therefore starts and lands on exactly the
/// picture the still icon shows, and every frame between is as smooth.
final class LineBlend {
  LineBlend._(
    this._a,
    this._b,
    this._straight, {
    required this.isClosed,
    this.vanishes = false,
  });

  /// Blends [a] into [b], lined up so that points travel as little as they can.
  /// [keepDirection] stops either from being turned round, for outlines whose
  /// direction tells their inside from their outside.
  factory LineBlend.between(
    Polybezier a,
    Polybezier b, {
    bool keepDirection = false,
  }) {
    final (p, q) = align(a, b, keepDirection: keepDirection);
    final (cutsP, cutsQ) = _commonCuts(p, q);
    final from = p.recutAt(cutsP), to = q.recutAt(cutsQ);
    final straight = Uint8List(from.segments);
    for (var k = 0; k < straight.length; k++) {
      straight[k] = from.straight[k] & to.straight[k];
    }
    return LineBlend._(
      from.xy,
      to.xy,
      straight,
      isClosed: a.isClosed && b.isClosed,
    );
  }

  /// Blends [c] into the point [at]: how a hole with no counterpart closes.
  factory LineBlend.toPoint(Polybezier c, Offset at) {
    final point = Float64List(c.xy.length);
    for (var i = 0; i < point.length; i += 2) {
      point[i] = at.dx;
      point[i + 1] = at.dy;
    }
    return LineBlend._(
      c.xy,
      point,
      c.straight,
      isClosed: c.isClosed,
      vanishes: true,
    );
  }

  final Float64List _a;
  final Float64List _b;
  final Uint8List _straight;

  /// Whether both ends are rings.
  final bool isClosed;

  /// Whether one end is no more than a point. A spring may well go beyond that,
  /// but what has closed stays closed.
  final bool vanishes;

  /// The same blend run the other way.
  LineBlend get reversed =>
      LineBlend._(_b, _a, _straight, isClosed: isClosed, vanishes: vanishes);

  /// Adds the contour [t] of the way through the blend to [out].
  void appendAt(Path out, double t) {
    final a = _a, b = _b;
    final u = vanishes ? t.clamp(0.0, 1.0) : t;
    double at(int i) => a[i] + (b[i] - a[i]) * u;
    out.moveTo(at(0), at(1));
    for (var k = 0; k < _straight.length; k++) {
      final i = 6 * k;
      if (_straight[k] == 1) {
        out.lineTo(at(i + 6), at(i + 7));
      } else {
        out.cubicTo(
          at(i + 2),
          at(i + 3),
          at(i + 4),
          at(i + 5),
          at(i + 6),
          at(i + 7),
        );
      }
    }
    if (isClosed) out.close();
  }

  /// [holes] in as few lots as it takes for none to lie over another of its lot,
  /// wherever they are on their way. There are none if that never happens, and
  /// nothing gets beyond the [edge] of the shape that they are holes in either.
  static List<List<LineBlend>> lotsOf(List<LineBlend> holes, LineBlend edge) {
    if (holes.isEmpty) return const <List<LineBlend>>[];

    // Whether every joint of [inner], or else any of them, is inside [outer], which
    // takes up no more than [box].
    bool isIn(
      Float64List inner,
      Float64List outer,
      Rect box,
      LineBlend blend, {
      required bool every,
    }) {
      for (var i = 0; i < inner.length; i += 6) {
        final x = inner[i], y = inner[i + 1];
        final isInside =
            x >= box.left &&
            x <= box.right &&
            y >= box.top &&
            y <= box.bottom &&
            Polybezier.windingOf(outer, blend._straight, x, y) != 0;
        if (isInside != every) return !every;
      }
      return every;
    }

    var stray = false;
    final apart = <Set<int>>[for (final _ in holes) <int>{}];
    for (var step = 1; step < 10; step++) {
      final rim = edge._at(step / 10), room = _boxOf(rim);
      final now = <Float64List>[for (final hole in holes) hole._at(step / 10)];
      final boxes = <Rect>[for (final xy in now) _boxOf(xy)];
      for (var i = 0; i < now.length; i++) {
        stray =
            stray ||
            !isIn(now[i], rim, room, edge, every: true) ||
            isIn(rim, now[i], boxes[i], holes[i], every: false);
        for (var j = 0; j < i; j++) {
          if (boxes[i].overlaps(boxes[j]) &&
              !apart[i].contains(j) &&
              (isIn(now[i], now[j], boxes[j], holes[j], every: false) ||
                  isIn(now[j], now[i], boxes[i], holes[i], every: false))) {
            apart[i].add(j);
          }
        }
      }
    }
    if (!stray && apart.every((others) => others.isEmpty)) {
      return const <List<LineBlend>>[];
    }
    final lots = <List<int>>[];
    for (var i = 0; i < holes.length; i++) {
      final lot = lots.where((lot) => !lot.any(apart[i].contains)).firstOrNull;
      lot == null ? lots.add(<int>[i]) : lot.add(i);
    }
    return <List<LineBlend>>[
      for (final lot in lots) <LineBlend>[for (final i in lot) holes[i]],
    ];
  }

  Float64List _at(double t) {
    final out = Float64List(_a.length);
    for (var i = 0; i < out.length; i++) {
      out[i] = _a[i] + (_b[i] - _a[i]) * t;
    }
    return out;
  }

  /// The joints of chords along the contour as it is half way.
  Float64List get halfWay => Polybezier.flatten(_at(0.5), _straight, 0.05);

  static Rect _boxOf(Float64List xy) {
    var left = xy[0], top = xy[1], right = left, bottom = top;
    for (var i = 2; i < xy.length; i += 2) {
      left = math.min(left, xy[i]);
      right = math.max(right, xy[i]);
      top = math.min(top, xy[i + 1]);
      bottom = math.max(bottom, xy[i + 1]);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// [count] points spread along one end of the blend, for inspection.
  static List<Offset> pointsOf(
    LineBlend blend,
    int count, {
    required bool end,
  }) {
    final path = Path();
    blend.appendAt(path, end ? 1 : 0);
    final metric = path.computeMetrics().firstOrNull;
    final start = Offset(
      end ? blend._b[0] : blend._a[0],
      end ? blend._b[1] : blend._a[1],
    );
    return <Offset>[
      for (var i = 0; i < count; i++)
        metric
                ?.getTangentForOffset(metric.length * i / (count - 1))
                ?.position ??
            start,
    ];
  }

  // ── lining up ─────────────────────────────────────────────────────────────

  static const int _probe = 24;
  static const int _around = 72;

  /// Turns and reopens the two so that each point of one lies as near as it can
  /// to its partner on the other.
  ///
  /// An open line has two ways to run. A ring can also start anywhere, and
  /// leaving two rings to start wherever their authors did makes them wring
  /// through each other on the way.
  static (Polybezier, Polybezier) align(
    Polybezier a,
    Polybezier b, {
    bool keepDirection = false,
  }) {
    if (!a.isClosed && !b.isClosed) {
      if (keepDirection) return (a, b);
      final p = a.roughSample(_probe), q = b.roughSample(_probe);
      var there = 0.0, back = 0.0;
      for (var i = 0; i < _probe; i++) {
        final j = _probe - 1 - i;
        there += _squared(p, i, q, i);
        back += _squared(p, i, q, j);
      }
      return (a, back < there ? b.reversed() : b);
    }
    // Hold one still and search round the other, which must be a ring.
    if (!b.isClosed) {
      final (q, p) = align(b, a, keepDirection: keepDirection);
      return (p, q);
    }
    final still = a.roughSample(_probe + 1);
    final ring = b.roughSample(_around + 1);
    var best = double.infinity;
    var offset = 0;
    var reversed = false;
    for (var way = 0; way < (keepDirection ? 1 : 2); way++) {
      for (var k = 0; k < _around; k++) {
        var cost = 0.0;
        for (var i = 0; i < _probe && cost < best; i++) {
          final step = i * _around ~/ _probe;
          final j = way == 0 ? (k + step) % _around : (k - step) % _around;
          cost += _squared(still, i, ring, j);
        }
        if (cost < best) {
          best = cost;
          offset = k;
          reversed = way == 1;
        }
      }
    }
    // A corner close by makes a better start than the nearest sample: both
    // outlines then turn in the same place.
    var start = b.length * offset / _around;
    var nearest = b.length * 1.5 / _around;
    for (var k = 0; k < b.segments; k++) {
      final gap = (b.lengths[k] - b.length * offset / _around).abs();
      if (gap < nearest) {
        nearest = gap;
        start = b.lengths[k];
      }
    }
    final opened = b.startingAt(start);
    return (a, reversed ? opened.reversed() : opened);
  }

  static double _squared(Float64List p, int i, Float64List q, int j) {
    final dx = p[2 * i] - q[2 * j], dy = p[2 * i + 1] - q[2 * j + 1];
    return dx * dx + dy * dy;
  }

  /// Where to cut each contour so that both end up with the same number of
  /// segments, and as many of their own joints as possible meet each other.
  static (Float64List, Float64List) _commonCuts(Polybezier a, Polybezier b) {
    final la = a.length, lb = b.length;
    final fa = <double>[for (final s in a.lengths) la > 0 ? s / la : 0];
    final fb = <double>[for (final s in b.lengths) lb > 0 ? s / lb : 0];

    // Joints at nearly the same distance round are the same feature drawn twice.
    const near = 0.03;
    final anchors = <(double, double)>[(0, 0)];
    var j = 1;
    for (var i = 1; i < fa.length - 1; i++) {
      while (j < fb.length - 1 && fb[j] < fa[i] - near) {
        j++;
      }
      if (j >= fb.length - 1) break;
      var pick = j;
      while (pick + 1 < fb.length - 1 &&
          (fb[pick + 1] - fa[i]).abs() < (fb[pick] - fa[i]).abs()) {
        pick++;
      }
      if ((fb[pick] - fa[i]).abs() <= near) {
        anchors.add((fa[i], fb[pick]));
        j = pick + 1;
      }
    }
    anchors.add((1, 1));

    // Between two anchors, each contour's remaining joints are cut into the
    // other in proportion.
    final cutsA = <double>[0], cutsB = <double>[0];
    void cut(double x, double y) {
      if (x - cutsA.last < 1e-5 && y - cutsB.last < 1e-5) return;
      cutsA.add(math.max(x, cutsA.last));
      cutsB.add(math.max(y, cutsB.last));
    }

    for (var n = 1; n < anchors.length; n++) {
      final (a0, b0) = anchors[n - 1];
      final (a1, b1) = anchors[n];
      final along = <double>[
        for (final f in fa)
          if (f > a0 + 1e-9 && f < a1 - 1e-9) (f - a0) / (a1 - a0),
        for (final f in fb)
          if (f > b0 + 1e-9 && f < b1 - 1e-9) (f - b0) / (b1 - b0),
      ]..sort();
      for (final u in along) {
        cut(a0 + (a1 - a0) * u, b0 + (b1 - b0) * u);
      }
      cut(a1, b1);
    }
    return (
      Float64List.fromList(<double>[for (final f in cutsA) f * la]),
      Float64List.fromList(<double>[for (final f in cutsB) f * lb]),
    );
  }
}

/// Where a part of a line lies along it, between two arc lengths, and how far it
/// strays from it on the way.
typedef _Span = ({double from, double to, double stray, Polybezier part});

/// A line that loses stretches of itself, or gets them back.
///
/// The crossed-out form of an icon is usually the same outline with a gap in it
/// for the stroke that crosses it out. Nothing about it needs to move: the gap
/// opens where it is.
final class LineGaps {
  LineGaps._(this._whole, this._kept);

  /// What of [whole] is left in those of [parts] that lie along it, within
  /// [tolerance], and which of them these are. Null if there are none, or if two of
  /// them lie on top of each other.
  static (LineGaps, Set<Polybezier>)? find(
    Polybezier whole,
    Iterable<Polybezier> parts,
    double tolerance,
  ) {
    final kept = <_Span>[
      for (final part in parts)
        if (_spanOf(whole, part, tolerance) case final span?) span,
    ];
    if (kept.isEmpty) return null;
    kept.sort((a, b) => a.from.compareTo(b.from));
    for (var i = 1; i < kept.length; i++) {
      if (kept[i].from < kept[i - 1].to) return null; // they overlap
    }
    final total = whole.length;
    if (kept.last.to > total && kept.last.to - total > kept.first.from) {
      return null;
    }
    final remains = <Polybezier>{for (final span in kept) span.part};
    return (LineGaps._(whole, kept), remains);
  }

  /// Whether [part] could be a stretch of [whole], going by its length and by the
  /// room it takes.
  static bool isInReach(Polybezier whole, Polybezier part, double tolerance) {
    // A dot lies along anything it touches, and that means nothing.
    if (part.isClosed || part.length < 1 || part.length > whole.length - 0.5) {
      return false;
    }
    final box = whole.bounds.inflate(tolerance), inner = part.bounds;
    return inner.left >= box.left &&
        inner.right <= box.right &&
        inner.top >= box.top &&
        inner.bottom <= box.bottom;
  }

  final Polybezier _whole;

  /// The stretches that stay, in order. On a ring the last may run past the
  /// seam.
  final List<_Span> _kept;

  /// The widest gap there is between two stretches. What an end is short of counts for
  /// less, for so it is where the line is only another size.
  double get widest {
    final before = _kept.first.from, after = _whole.length - _kept.last.to;
    var most = _whole.isClosed ? before + after : math.max(before, after) / 4;
    for (var i = 1; i < _kept.length; i++) {
      most = math.max(most, _kept[i].from - _kept[i - 1].to);
    }
    return most;
  }

  /// How each of them becomes the part itself, where that is drawn a hair
  /// differently.
  late final List<LineBlend>? _eases =
      _kept.every((k) => k.stray <= rounding)
          ? null
          : <LineBlend>[
            for (final k in _kept)
              LineBlend.between(
                _line.stretch(
                  _fromCut(k.from),
                  _fromCut(k.from) + k.to - k.from,
                ),
                k.part,
              ),
          ];

  /// Adds the line to [out] with its gaps [open] of the way open, and what is left
  /// of it [eased] of the way over to the parts themselves, which it may be once
  /// they are.
  ///
  /// A gap between two stretches opens from its middle. An end that goes
  /// missing is drawn back from the tip.
  void appendAt(Path out, double open, [double eased = 0]) {
    final total = _whole.length;
    if (open <= 0) return _whole.appendTo(out);
    if (eased > 0 && _eases != null) {
      for (final blend in _eases) {
        blend.appendAt(out, eased);
      }
      return;
    }
    final n = _kept.length;
    for (var i = 0; i < n; i++) {
      final from = _kept[i].from, to = _kept[i].to;
      double before, after;
      if (i > 0) {
        before = (from - _kept[i - 1].to) / 2;
      } else if (_whole.isClosed) {
        before = (from + total - _kept[n - 1].to) / 2;
      } else {
        before = from;
      }
      if (i < n - 1) {
        after = (_kept[i + 1].from - to) / 2;
      } else if (_whole.isClosed) {
        after = (_kept[0].from + total - to) / 2;
      } else {
        after = total - to;
      }
      final start = _fromCut(from - before * (1 - open));
      final length = to - from + (before + after) * (1 - open);
      _line.appendRange(out, start, start + length);
    }
  }

  /// Where to open a ring so that nothing left of it runs over the opening: the
  /// middle of a gap.
  late final double _cut =
      _whole.isClosed
          ? (_kept.last.to + _kept.first.from + _whole.length) /
              2 %
              _whole.length
          : 0;
  late final Polybezier _line = _cut == 0 ? _whole : _whole.startingAt(_cut);

  /// Where on [_line] the arc length [at] of the whole is.
  double _fromCut(double at) {
    if (!_whole.isClosed) return at;
    final total = _whole.length;
    final from = (at - _cut) % total;
    // A hair short of the opening is on it.
    return total - from < 1e-6 ? 0 : from;
  }

  /// Where along [whole] the line [part] lies, or null if it strays from it by
  /// more than [tolerance].
  static _Span? _spanOf(Polybezier whole, Polybezier part, double tolerance) {
    if (!isInReach(whole, part, tolerance)) return null;
    final total = whole.length;
    const dense = 192;
    final track = _tracks[whole] ??= whole.roughSample(dense + 1);
    // Either way round, on a line that comes back to where it starts.
    double wrapped(double step) =>
        !whole.isClosed || step.abs() <= total / 2
            ? step
            : step - total * step.sign;

    // Where on the line the point [p] is: anywhere, or no further than [reach] from
    // the place [last].
    var stray = 0.0;
    double? locate(Offset p, [double? last, double reach = 0]) {
      var best = double.infinity;
      var at = 0.0;
      for (var i = 0; i < dense; i++) {
        if (last != null && wrapped(i / dense * total - last).abs() > reach) {
          continue;
        }
        final ax = track[2 * i], ay = track[2 * i + 1];
        final dx = track[2 * i + 2] - ax, dy = track[2 * i + 3] - ay;
        final l2 = dx * dx + dy * dy;
        final u = l2 > 0 ? ((p.dx - ax) * dx + (p.dy - ay) * dy) / l2 : 0.0;
        final t =
            u < 0
                ? 0.0
                : u > 1
                ? 1.0
                : u;
        final ex = p.dx - ax - dx * t, ey = p.dy - ay - dy * t;
        final d = ex * ex + ey * ey;
        if (d < best) {
          best = d;
          at = (i + t) / dense * total;
        }
      }
      if (best > tolerance * tolerance) return null;
      stray = math.max(stray, best);
      return at;
    }

    // That is near enough to follow the part along the line. Its ends have to be
    // where they are, for that is where the gaps begin.
    double settle(double at, Offset p) {
      for (var round = 0; round < 4; round++) {
        final off = p - whole.pointAt(at), way = whole.tangentAt(at);
        at = (at + off.dx * way.dx + off.dy * way.dy).clamp(0.0, total);
      }
      return at;
    }

    const probes = 12;
    final pace = part.length / probes, give = 0.8 * pace + 0.5;
    // How far it runs along the line from the place [at], which its point [from] is
    // at, to its beginning or to its end.
    double? follow(double at, int from, int way) {
      var run = 0.0;
      for (var i = from + way; i >= 0 && i <= probes; i += way) {
        final p = part.pointAt(part.length * i / probes);
        var next = locate(p, at, pace + give);
        if (next == null) return null;
        if (i == 0 || i == probes) next = settle(next, p);
        final step = wrapped(next - at);
        if ((step.abs() - pace).abs() > give) return null;
        run += step;
        at = next;
      }
      return run;
    }

    // Where the line crosses itself, or an end of it lies on the rest, a point is in
    // two places at once. Not all of the part is, and from any other point there is
    // no mistaking which way it goes.
    for (final from in const <int>[6, 4, 8]) {
      stray = 0;
      final at = locate(part.pointAt(part.length * from / probes));
      if (at == null) return null;
      final back = follow(at, from, -1), on = follow(at, from, 1);
      if (back == null || on == null) continue;
      // Lying on the line is not enough; it has to run along it, once.
      final travelled = on - back, slack = 0.08 * part.length + 2 * tolerance;
      if ((travelled.abs() - part.length).abs() > slack) continue;
      final first = at + math.min(back, on);
      final start = whole.isClosed ? first % total : first;
      return (
        from: start,
        to: start + travelled.abs(),
        stray: math.sqrt(stray),
        part: part,
      );
    }
    return null;
  }

  static final Expando<Float64List> _tracks = Expando<Float64List>('LineGaps');
}

/// Decides which parts of one icon become which parts of another.
final class PieceMatcher {
  /// Matches [from] against [to].
  PieceMatcher(this.from, this.to);

  /// The parts to be matched, on either side.
  final List<IconPiece> from, to;

  /// Pairs that between them move the least, and keep the icon balanced while
  /// they do.
  ///
  /// Travel alone would turn a menu into a cross out of its middle bar and one
  /// other, lopsidedly. So the parts chosen on either side also have to balance
  /// about the middle of their own icon. That retires the middle bar, and the
  /// outer two fold in symmetrically.
  List<(int, int)> match() {
    final n = from.length, m = to.length;
    if (n == 0 || m == 0) return const <(int, int)>[];
    final ends = <Float64List>[for (final b in to) _pointsOf(b)];
    final cost = <Float64List>[for (final _ in from) Float64List(m)];
    for (var i = 0; i < n; i++) {
      final points = _pointsOf(from[i]);
      for (var j = 0; j < m; j++) {
        cost[i][j] = _travel(from[i], points, to[j], ends[j]);
      }
    }
    final partner = assign(cost);

    // Optimal for travel. If one side has parts to spare, trading a used one
    // for a spare while that lowers travel and tilt together settles which.
    if (n > m) {
      _balance(from, partner, cost);
    } else if (m > n) {
      final back = _invert(partner, m);
      _balance(to, back, _transpose(cost));
      partner.setAll(0, _invert(back, n));
    }
    return <(int, int)>[
      for (var i = 0; i < n; i++)
        if (partner[i] >= 0) (i, partner[i]),
    ];
  }

  /// Improves [partner], which leaves some of [pieces] unused.
  ///
  /// It only ever trades one for its like: a bar of a menu for another. Anything else in
  /// its place would be a mistake, however well it kept the balance.
  static void _balance(
    List<IconPiece> pieces,
    List<int> partner,
    List<Float64List> cost,
  ) {
    final middle = _middle(pieces);
    final n = pieces.length;
    final x = <double>[for (final p in pieces) p.centroid.dx - middle.dx];
    final y = <double>[for (final p in pieces) p.centroid.dy - middle.dy];
    var tiltX = 0.0, tiltY = 0.0;
    var used = 0;
    for (var i = 0; i < n; i++) {
      if (partner[i] < 0) continue;
      used++;
      tiltX += x[i];
      tiltY += y[i];
    }
    for (var pass = 0; pass < 4; pass++) {
      var improved = false;
      for (var i = 0; i < n; i++) {
        for (var k = 0; k < n && partner[i] >= 0; k++) {
          if (partner[k] >= 0) continue;
          final j = partner[i];
          final tx = tiltX - x[i] + x[k], ty = tiltY - y[i] + y[k];
          final gain =
              cost[i][j] -
              cost[k][j] +
              1.5 /
                  used *
                  (math.sqrt(tiltX * tiltX + tiltY * tiltY) -
                      math.sqrt(tx * tx + ty * ty));
          if (gain <= 1e-6 || !_isSame(pieces[i], pieces[k])) continue;
          partner[k] = j;
          partner[i] = -1;
          tiltX = tx;
          tiltY = ty;
          improved = true;
        }
      }
      if (!improved) return;
    }
  }

  static Offset _middle(List<IconPiece> pieces) {
    var sum = Offset.zero;
    var length = 0.0;
    for (final p in pieces) {
      sum += p.centroid * p.length;
      length += p.length;
    }
    return length > 0 ? sum / length : pieces.first.centroid;
  }

  /// How many steps apart the points are that [_travel] goes by, one after the other
  /// to the end of a line or round a ring. A power of two.
  static const int _around = 16;

  static Float64List _pointsOf(IconPiece piece) =>
      _points[piece] ??= piece.outline.curve.roughSample(_around + 1);

  static final Expando<Float64List> _points = Expando<Float64List>(
    'PieceMatcher',
  );

  /// Roughly how far a point of [a], which goes through [ps], has to go to reach
  /// [b], which goes through [qs], with a little added for each way the two are
  /// different kinds of thing.
  static double _travel(
    IconPiece a,
    Float64List ps,
    IconPiece b,
    Float64List qs,
  ) => math.sqrt(_squaredTravel(a, ps, b, qs)) + _unlike(a, b);

  static double _unlike(IconPiece a, IconPiece b) {
    final (isRing, length) = _kindOf(a);
    final (meetsRing, other) = _kindOf(b);
    return unlike(length, other) +
        (isRing == meetsRing ? 0 : 1.5) +
        (a.isFill == b.isFill ? 0 : 1);
  }

  /// Whether [piece] goes round something, and how long it is. What goes round no more
  /// than a line is as good as that: a bar, or an arrow in a set of solids.
  static (bool, double) _kindOf(IconPiece piece) {
    final curve = piece.outline.curve, half = piece.length / 2;
    return curve.isClosed && curve.doubleArea.abs() > 0.2 * half * half
        ? (true, piece.length)
        : (false, curve.isClosed ? half : piece.length);
  }

  /// Whether [a] is much the same as [b], wherever the two are.
  static bool _isSame(IconPiece a, IconPiece b) {
    // What there is to travel for all of it is only the way from here to there.
    final way = (a.centroid - b.centroid).distanceSquared;
    final all = _squaredTravel(a, _pointsOf(a), b, _pointsOf(b));
    return math.sqrt(math.max(0, all - way)) + _unlike(a, b) < 1.5;
  }

  static double _squaredTravel(
    IconPiece a,
    Float64List ps,
    IconPiece b,
    Float64List qs,
  ) {
    final p = a.outline.curve, q = b.outline.curve;
    final isRing = p.isClosed, meetsRing = q.isClosed && !isRing;
    var best = double.infinity;
    // A ring may meet its partner starting anywhere; a line only at its ends.
    final starts = isRing || meetsRing ? _around : 1;
    for (var way = 0; way < 2; way++) {
      for (var k = 0; k < starts; k++) {
        var sum = 0.0;
        // Every other point tells enough.
        for (var i = 0; i <= _around && sum < best; i += 2) {
          final j = way == 0 ? i : _around - i;
          final u = 2 * (isRing ? (i + k) & (_around - 1) : i);
          final v = 2 * (meetsRing ? (j + k) & (_around - 1) : j);
          final dx = ps[u] - qs[v], dy = ps[u + 1] - qs[v + 1];
          sum += dx * dx + dy * dy;
        }
        if (sum < best) best = sum;
      }
    }
    return best / (_around / 2 + 1);
  }

  /// What it costs two lines to be of the lengths [a] and [b]. Like should become
  /// like: a frame a frame and a dot a dot, even when a smaller part happens to
  /// lie closer.
  static double unlike(double a, double b) =>
      2.5 * (math.log(a + 1) - math.log(b + 1)).abs();

  static List<Float64List> _transpose(List<Float64List> c) => <Float64List>[
    for (var j = 0; j < c.first.length; j++)
      Float64List.fromList(<double>[for (final row in c) row[j]]),
  ];

  static List<int> _invert(List<int> partner, int length) {
    final out = List<int>.filled(length, -1);
    for (var i = 0; i < partner.length; i++) {
      if (partner[i] >= 0) out[partner[i]] = i;
    }
    return out;
  }

  /// How many ways there may be to match two lists before one is as good as
  /// another. The work of finding the best goes with the cube of what is in them.
  static const int crowd = 1600;

  /// For each row of [cost] the column that makes the total least, or -1 where
  /// there are not enough to go round.
  static List<int> assign(List<Float64List> cost) {
    final n = cost.length;
    if (n == 0 || cost.first.isEmpty) return List<int>.filled(n, -1);
    if (n * cost.first.length > crowd) {
      return List<int>.generate(n, (i) => i < cost.first.length ? i : -1);
    }
    // Geometry made by hand may hold anything, and there is no choosing the least of
    // what cannot be compared.
    for (final row in cost) {
      for (var j = 0; j < row.length; j++) {
        if (!row[j].isFinite) row[j] = 1e6;
      }
    }
    return n <= cost.first.length
        ? _assign(cost)
        : _invert(_assign(_transpose(cost)), n);
  }

  /// The Hungarian method, for no more rows than columns.
  static List<int> _assign(List<Float64List> cost) {
    final n = cost.length, m = cost.first.length;
    final u = Float64List(n + 1), v = Float64List(m + 1);
    final row = List<int>.filled(m + 1, 0), way = List<int>.filled(m + 1, 0);
    final least = Float64List(m + 1);
    final seen = List<bool>.filled(m + 1, false);
    for (var i = 1; i <= n; i++) {
      row[0] = i;
      var j0 = 0;
      least.fillRange(0, m + 1, double.infinity);
      seen.fillRange(0, m + 1, false);
      do {
        seen[j0] = true;
        final i0 = row[j0], costs = cost[i0 - 1];
        var delta = double.infinity;
        var j1 = 0;
        for (var j = 1; j <= m; j++) {
          if (seen[j]) continue;
          final reduced = costs[j - 1] - u[i0] - v[j];
          if (reduced < least[j]) {
            least[j] = reduced;
            way[j] = j0;
          }
          if (least[j] < delta) {
            delta = least[j];
            j1 = j;
          }
        }
        for (var j = 0; j <= m; j++) {
          if (seen[j]) {
            u[row[j]] += delta;
            v[j] -= delta;
          } else {
            least[j] -= delta;
          }
        }
        j0 = j1;
      } while (row[j0] != 0);
      while (j0 != 0) {
        final j1 = way[j0];
        row[j0] = row[j1];
        j0 = j1;
      }
    }
    final out = List<int>.filled(n, -1);
    for (var j = 1; j <= m; j++) {
      if (row[j] > 0) out[row[j] - 1] = j - 1;
    }
    return out;
  }
}
