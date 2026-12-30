// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../icon_contour.dart';
import 'shape_blend.dart';
import 'shape_figure.dart';

/// Parts of one icon and of another that have most of their ink in the same place,
/// such as an outline and its solid form, a padlock and what it looks like open, or a
/// bell and what a slash leaves of it.
final class Kin {
  Kin._(this._pens, this._middles);

  /// The parts of the first icon, and of the second.
  final List<IconPiece> goes = <IconPiece>[], comes = <IconPiece>[];

  /// How wide the lines of either icon are.
  final (double, double) _pens;

  /// The lines whose middle is closer to the edges of the solids in the other icon
  /// than their own edge is, and how much of it is there.
  final Map<IconPiece, double> _middles;

  /// What there is of the kind among [sources] and [targets], whose lines are [pens]
  /// units wide.
  ///
  /// Two solids have to have [least] of their edges in common, one's part and the
  /// other's taken together. Two lines that [belong] together are kin however little
  /// they have. Not all of them are close, see [isClose].
  static List<Kin> among(
    List<IconPiece> sources,
    List<IconPiece> targets,
    (double, double) pens, {
    required double least,
    required Set<(IconPiece, IconPiece)> belong,
  }) {
    final n = sources.length, m = targets.length;
    final ties = _Ties(n, m);
    final outer = <IconPiece, double>{}, middle = <IconPiece, double>{};
    final maybe = <(int, int)>[];
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < m; j++) {
        final a = sources[i], b = targets[j];
        if (belong.contains((a, b))) ties.join(i, j);
        if (!_mayBeKin(a, b, pens)) continue;
        final p = InkMap.of(a, pens.$1), q = InkMap.of(b, pens.$2);
        if (a.ink.fill == b.ink.fill) {
          final there = p.edgeSharedWith(q), back = q.edgeSharedWith(p);
          if (!a.ink.fill) {
            ties.lay(i, j, there, back);
          } else if (there + back > least ||
              p.sharedWith(q) > 0.5 * math.min(p.area, q.area)) {
            ties.join(i, j);
          }
          continue;
        }
        final (line, solid) = a.ink.fill ? (b, a) : (a, b);
        final seam = a.ink.fill ? _Seam(line, q, p) : _Seam(line, p, q);
        a.ink.fill
            ? ties.lay(i, j, seam.ofSolid, seam.ofLine)
            : ties.lay(i, j, seam.ofLine, seam.ofSolid);
        outer[line] = (outer[line] ?? 0) + seam.outer;
        middle[line] = (middle[line] ?? 0) + seam.middle;
        if (seam.isTight) {
          ties.join(i, j);
        } else if (seam.within > 0.5) {
          maybe.add((i, j));
        }
      }
    }
    // What a solid has most of is swallowed up by it, unless it is a mark and the
    // solid has another one cut out across it. That is no line's edge.
    for (final (i, j) in maybe) {
      final known = sources[i].ink.fill ? ties.there[i] : ties.back[j];
      if (_Ties.sum(known) > 0.9) ties.join(i, j);
    }
    ties.joinWhatLiesOnOthers();

    middle.removeWhere((line, share) => share <= outer[line]!);
    final found = <int, Kin>{};
    for (var i = 0; i < n + m; i++) {
      final kin = found[ties.root(i)] ??= Kin._(pens, middle);
      i < n ? kin.goes.add(sources[i]) : kin.comes.add(targets[i - n]);
    }
    return <Kin>[
      for (final kin in found.values)
        if (kin.goes.isNotEmpty &&
            kin.comes.isNotEmpty &&
            (kin.isClose || kin._isTile) &&
            !kin._isDash(sources, targets))
          kin,
    ];
  }

  /// Whether it is worth looking at the ink of the two. Mostly it is not, and that
  /// takes next to nothing to tell.
  static bool _mayBeKin(IconPiece a, IconPiece b, (double, double) pens) =>
      a.opacity == b.opacity &&
      a.bounds.inflate(pens.$1).overlaps(b.bounds.inflate(pens.$2)) &&
      (a.ink.fill || b.ink.fill || _runsAlong(a, b) || _runsAlong(b, a));

  /// Whether a good part of [line] is close enough to [other] for them to have edges
  /// in common.
  static bool _runsAlong(IconPiece line, IconPiece other) {
    final points = _trackOf(line), track = _trackOf(other);
    // With a point for every unit and a half at the least, this far from one is up
    // to a unit from the line itself.
    const near = 1.5;
    final room = other.bounds.inflate(near);
    final step = points.length ~/ 16 * 2;
    var close = 0;
    for (var i = 0; i < points.length; i += step) {
      final x = points[i], y = points[i + 1];
      if (x < room.left || x > room.right || y < room.top || y > room.bottom) {
        continue;
      }
      for (var j = 0; j < track.length; j += 2) {
        final dx = x - track[j], dy = y - track[j + 1];
        if (dx * dx + dy * dy > near * near) continue;
        if (++close == 3) return true;
        break;
      }
    }
    return false;
  }

  static Float64List _trackOf(IconPiece line) =>
      _tracks[line] ??= line.outline.curve.roughSample(
        (line.length / 1.5).clamp(16, 64).ceil() + 1,
      );

  static final Expando<Float64List> _tracks = Expando<Float64List>('Kin');

  late final InkMap _before = InkMap.ofAll(goes, _pens.$1);
  late final InkMap _after = InkMap.ofAll(comes, _pens.$2);
  late final InkMap _both = _before & _after;

  /// How much of its edges either of the two shares with the other.
  late final (double, double) _edgesOfEach = () {
    (double, double) between(InkMap a, InkMap b) => (
      a.edgeSharedWith(b),
      b.edgeSharedWith(a),
    );
    final edges = between(_before, _after);
    if (!goes.followedBy(comes).any(_middles.containsKey)) return edges;
    InkMap thin(List<IconPiece> parts, double pen) => parts
        .map(
          (part) =>
              _middles.containsKey(part)
                  ? InkMap.middleOf(part)
                  : InkMap.of(part, pen),
        )
        .reduce((a, b) => a | b);
    final middles = between(thin(goes, _pens.$1), thin(comes, _pens.$2));
    return middles.$1 + middles.$2 > edges.$1 + edges.$2 ? middles : edges;
  }();

  /// The two taken together. For an outline and its solid form it is about one and a
  /// half.
  late final double _edges = _edgesOfEach.$1 + _edgesOfEach.$2;

  /// Whether they have enough in common for one to be a state of the other. If not, all
  /// there is to it is that one is a tile with room for the other on it.
  bool get isClose {
    if (_edges > 1) return true;
    if (!goes.followedBy(comes).any((part) => part.ink.fill)) return false;
    final a = _before.area, b = _after.area, both = _both.area;
    // What has other edges may yet be the same, only bolder or sharper.
    return both > 0.6 * math.min(a, b) &&
        (_edges > 0.7 || both > 0.6 * (a + b - both));
  }

  /// Whether one of them is a tile with something cut out of it, and so much larger that
  /// there is room on it for the other.
  bool get _isTile {
    final isFirst = _before.area > _after.area;
    final (tile, sign) = isFirst ? (_before, _after) : (_after, _before);
    if (tile.area < 2 * sign.area || _both.area < 0.6 * sign.area) return false;
    final figures = <Figure>[
      for (final part in isFirst ? goes : comes)
        if (part.ink.fill) Figure.of(part),
    ];
    if (figures.every((figure) => figure.holes.isEmpty)) return false;
    final whole = InkMap.within(
      figures.map((figure) => figure.edge.flattened(0.1)),
    );
    return sign.sharedWith(whole) > 0.9 * sign.area;
  }

  /// Whether one is but a dash to the other, which has nothing to do with it. That is so
  /// if it only touches that, or if there is something much more like that in the dash's
  /// own icon, out of [sources] or [targets].
  bool _isDash(List<IconPiece> sources, List<IconPiece> targets) {
    final a = _before.area, b = _after.area, both = _both.area, isFirst = a > b;
    final share = isFirst ? _edgesOfEach.$1 : _edgesOfEach.$2;
    if (share > 0.15 || both > 0.15 * math.max(a, b)) return false;
    if (both < 0.5 * math.min(a, b)) return true;
    final (wholes, dashes, all) =
        isFirst ? (goes, comes, targets) : (comes, goes, sources);
    bool isLike(IconPiece a, IconPiece b) =>
        a.ink.fill == b.ink.fill &&
        a.outline.isClosed == b.outline.isClosed &&
        Figure.of(a).isBuiltLike(Figure.of(b)) &&
        PieceMatcher.unlike(a.length, b.length) < 1.2;
    return all.any(
      (other) =>
          !dashes.contains(other) &&
          wholes.any((whole) => isLike(whole, other)),
    );
  }

  /// Whether there are both lines and solids among them. Neither has anything in the
  /// other to bend into.
  bool get isMixed {
    final parts = goes.followedBy(comes);
    return parts.any((p) => p.ink.fill) && !parts.every((p) => p.ink.fill);
  }

  /// Whether they are one part each.
  bool get isPair => goes.length == 1 && comes.length == 1;

  /// Whether they are one part each, put together in the same way, and so could well
  /// be one thing that has moved or changed its shape.
  late final bool _isOne = () {
    if (isMixed || !isPair) return false;
    final a = goes.single, b = comes.single;
    return a.ink.fill
        ? Figure.of(a).isBuiltLike(Figure.of(b))
        : a.outline.isClosed == b.outline.isClosed;
  }();

  /// Whether it would be a mess for the one to bend into the other, with [half] for
  /// ink half way.
  ///
  /// There is no bending a ring into one that a slash has cut open. What is the same
  /// in both would be gone on the way, only to come back. And a detail that is new in
  /// the middle of a shape would grow out of a wall, as a blot.
  bool isMessy(InkMap half) {
    final both = _both.area, apart = _before.area + _after.area - 2 * both;
    final lost = (_both - half).area, stray = (half - (_before | _after)).area;
    if (_isOne) {
      // A chevron may have a leg in common with the same one upside down. That is no
      // leg that stays. If it is as slim as ever on the way, it turns over neatly.
      final least = math.min(_before.area, _after.area);
      final most = math.max(_before.area, _after.area);
      if (both < 0.6 * least &&
          half.area > 0.8 * most &&
          half.area < 1.1 * least) {
        return false;
      }
      // A knob that slides takes a bite out of what it slides on, but no more than
      // half of what it changes there.
      if (lost > 0.1 * both && lost > 0.6 * apart) return true;
      if (lost > 0.3 * both && !_hasKnob) return true;
      // Nothing slides where one has all that the other has.
      final isMore = both > 0.95 * least;
      return stray > math.max((isMore ? 0.2 : 0.35) * both, 0.65 * apart);
    }
    // The more alike the two are, the less of a detour there is reason for.
    return _edges > 1
        ? lost > 0.06 * both ||
            lost + stray > (0.5 * apart).clamp(0.1 * both, 0.3 * both)
        : lost > 0.12 * both ||
            lost + stray > math.max(0.15 * both, 0.5 * apart);
  }

  /// Whether there may be a knob in it, that is, a hole as large as one in the other.
  bool get _hasKnob => Figure.of(goes.single).holes.any(
    (hole) => Figure.of(comes.single).holes.any((other) {
      final a = hole.doubleArea.abs(), b = other.doubleArea.abs();
      return math.min(a, b) > 0.8 * math.max(a, b);
    }),
  );

  /// Whether [part] is a line that is the edge of a solid in the other icon. All it
  /// has to do is to become a hair.
  bool isEdge(IconPiece part) => (_middles[part] ?? 0) > 0.7;

  /// Whether the second is a solid that comes up over the first, as it does over the
  /// lines of an icon that is drawn in those.
  bool get fillsIn => _covers(_after, _before, goes, _pens.$1);

  /// The same the other way round.
  bool get empties => _covers(_before, _after, comes, _pens.$2);

  bool _covers(InkMap solid, InkMap whole, List<IconPiece> parts, double pen) {
    if (solid.area <= 1.25 * whole.area) return false;
    final inner = parts.where((part) => !isEdge(part));
    if (inner.isEmpty) return true;
    final ink = InkMap.ofAll(inner, pen);
    return ink.sharedWith(solid) > 0.95 * ink.area;
  }

  /// Each part with the one on the other side that it has the most in common with.
  Set<(IconPiece, IconPiece)> get couples {
    double shared(IconPiece a, IconPiece b) =>
        InkMap.of(a, _pens.$1).sharedWith(InkMap.of(b, _pens.$2));
    return <(IconPiece, IconPiece)>{
      for (final a in goes)
        (a, comes.reduce((b, c) => shared(a, c) > shared(a, b) ? c : b)),
      for (final b in comes)
        (goes.reduce((a, c) => shared(c, b) > shared(a, b) ? c : a), b),
    };
  }
}

/// Which of the parts of two icons belong together.
final class _Ties {
  _Ties(this._n, int m)
    : _group = List<int>.generate(_n + m, (i) => i),
      there = <Float64List>[for (var i = 0; i < _n; i++) Float64List(m)],
      back = <Float64List>[for (var j = 0; j < m; j++) Float64List(_n)];

  final int _n;

  /// For each part of both, one after the other, one that it belongs to.
  final List<int> _group;

  /// How much of the edge of each part of the first icon lies on that of each of the
  /// second, and the other way round.
  final List<Float64List> there, back;

  /// The part that stands for all of those that the [i]th belongs to.
  int root(int i) => _group[i] == i ? i : _group[i] = root(_group[i]);

  void join(int i, int j) => _group[root(i)] = root(_n + j);

  void lay(int i, int j, double here, double other) {
    there[i][j] = here;
    back[j][i] = other;
  }

  static double sum(Float64List shares) =>
      shares.fold(0, (sum, share) => sum + share);

  /// Lines are never far from one another. For them to be kin, one has to lie on the
  /// other, or on several that the other icon has in its place.
  void joinWhatLiesOnOthers() {
    void joinAll(List<Float64List> shares, void Function(int, int) join) {
      for (final (i, row) in shares.indexed) {
        if (sum(row) < 0.7) continue;
        for (final (j, share) in row.indexed) {
          if (share > 0.2) join(i, j);
        }
      }
    }

    joinAll(there, join);
    joinAll(back, (j, i) => join(i, j));
  }
}

/// How a line of one icon lies along a solid of the other.
///
/// Some sets draw the solid form of an outline over its outer edge, and others fill
/// the very same path.
final class _Seam {
  factory _Seam(IconPiece line, InkMap ink, InkMap solid) {
    final hair = InkMap.middleOf(line);
    final shared = ink.sharedWith(solid);
    return _Seam._(
      // The inner edge is somewhere in the solid.
      outer: 2 * ink.edgeSharedWith(solid),
      onOuter: solid.edgeSharedWith(ink),
      middle: hair.edgeSharedWith(solid),
      onMiddle: solid.edgeSharedWith(hair),
      within: shared / ink.area,
      covers: shared / solid.area,
    );
  }

  _Seam._({
    required this.outer,
    required this.middle,
    required this.within,
    required double onOuter,
    required double onMiddle,
    required double covers,
  }) : ofSolid = math.max(onOuter, onMiddle),
       isTight =
           outer / 2 + onOuter > 0.7 ||
           middle + onMiddle > 0.7 ||
           within > 0.9 ||
           covers > 0.5 ||
           // A mark that is cut out of the solid, or a line that mostly is not.
           math.max(outer, middle) > 0.6 && (within < 0.1 || within > 0.5);

  /// How much of the outer edge of the line, and of its middle, is the edge of the
  /// solid.
  final double outer, middle;
  double get ofLine => math.max(outer, middle);

  /// How much of the edge of the solid it accounts for.
  final double ofSolid;

  /// How much of its ink the solid has.
  final double within;

  /// Whether that is enough for the one to be a form of the other, or a part of it.
  final bool isTight;
}

/// Where a drawing has ink, for telling how much of it another has as well.
///
/// It is looked at along lines across the icon and down it, half a unit apart, and
/// what is known of each is where on it the ink begins and ends.
final class InkMap {
  InkMap._(this._across, this._down);

  InkMap._of(_Chords chords, {bool evenOdd = false})
    : _across = _Lines.through(chords, 0, evenOdd: evenOdd),
      _down = _Lines.through(chords, 1, evenOdd: evenOdd);

  /// The ink within [contours], each given by the joints of chords along it.
  factory InkMap.within(
    Iterable<Float64List> contours, {
    bool evenOdd = false,
  }) {
    final chords = _Chords();
    contours.forEach(chords.addShape);
    return InkMap._of(chords, evenOdd: evenOdd);
  }

  /// The ink of [lines] that are [width] units wide and end in [cap], each given by
  /// the joints of chords along it and by whether it is closed.
  factory InkMap.along(
    Iterable<(Float64List, bool)> lines,
    double width,
    StrokeCap cap,
  ) {
    final chords = _Chords();
    for (final (xy, isClosed) in lines) {
      chords.addLine(xy, width / 2, isClosed: isClosed, cap: cap);
    }
    return InkMap._of(chords);
  }

  /// The ink of a [part], whose lines are drawn with a [pen] that is always the same
  /// for the same part.
  factory InkMap.of(IconPiece part, double pen) =>
      _made[part] ??= _read(part, pen);

  /// A [line] as thin as a hair, so that all it has is the edge of what it goes
  /// round.
  factory InkMap.middleOf(IconPiece line) =>
      _middles[line] ??= InkMap.along(_linesOf(line), 0.1, StrokeCap.butt);

  static List<(Float64List, bool)> _linesOf(IconPiece part) =>
      <(Float64List, bool)>[
        for (final c in part.contours) (c.curve.flattened(0.1), c.isClosed),
      ];

  static InkMap _read(IconPiece part, double pen) {
    final ink = part.ink;
    final lines = _linesOf(part);
    InkMap solid() =>
        InkMap.within(lines.map((l) => l.$1), evenOdd: ink.evenOdd);
    InkMap drawn() => InkMap.along(lines, pen * ink.weight, ink.cap);
    if (!ink.stroke) return solid();
    return ink.fill ? solid() | drawn() : drawn();
  }

  /// The ink of all of [parts].
  factory InkMap.ofAll(Iterable<IconPiece> parts, double pen) =>
      parts.map((part) => InkMap.of(part, pen)).reduce((a, b) => a | b);

  static final Expando<InkMap> _made = Expando<InkMap>('InkMap');
  static final Expando<InkMap> _middles = Expando<InkMap>('InkMap');

  final _Lines _across, _down;

  /// How much ink there is, in square units.
  late final double area = (_across.length + _down.length) / 2 * _Lines.apart;

  // Which of the four there is ink on: neither, this, the other and both.
  InkMap operator |(InkMap other) => _with(other, 0xE);
  InkMap operator &(InkMap other) => _with(other, 0x8);
  InkMap operator -(InkMap other) => _with(other, 0x2);

  InkMap _with(InkMap other, int which) => InkMap._(
    _across.combined(other._across, which),
    _down.combined(other._down, which),
  );

  /// The same as the area of this & [other], at a fraction of the cost.
  double sharedWith(InkMap other) =>
      (_across.lengthSharedWith(other._across) +
          _down.lengthSharedWith(other._down)) /
      2 *
      _Lines.apart;

  /// How much of the edge of this is that of [other] too, from 0 to 1.
  double edgeSharedWith(InkMap other) {
    final of = _across.ends + _down.ends;
    return of == 0
        ? 0
        : (_across.endsSharedWith(other._across) +
                _down.endsSharedWith(other._down)) /
            of;
  }
}

/// The chords that make up the outlines of some shapes, as four numbers each.
final class _Chords {
  Float64List xy = Float64List(256);
  int length = 0;

  void _add(double ax, double ay, double bx, double by) {
    final i = length;
    if (i == xy.length) xy = Float64List(2 * i)..setRange(0, i, xy);
    xy[i] = ax;
    xy[i + 1] = ay;
    xy[i + 2] = bx;
    xy[i + 3] = by;
    length = i + 4;
  }

  /// Adds a shape with these [corners]. Whatever is filled is closed.
  void addShape(Float64List corners) {
    final n = corners.length;
    for (var i = 2; i < n; i += 2) {
      _add(corners[i - 2], corners[i - 1], corners[i], corners[i + 1]);
    }
    _add(corners[n - 2], corners[n - 1], corners[0], corners[1]);
  }

  /// Adds what a line through [joints] covers that reaches [half] of its width to
  /// either side: a heap of strips, with a disc on every corner and round end.
  void addLine(
    Float64List joints,
    double half, {
    required bool isClosed,
    required StrokeCap cap,
  }) {
    final last = joints.length - 2;
    if (cap == StrokeCap.round && !isClosed) {
      _addDisc(joints[0], joints[1], half);
      _addDisc(joints[last], joints[last + 1], half);
    }
    final reach = cap == StrokeCap.square && !isClosed ? 1.0 : 0.0;
    var ux = 0.0, uy = 0.0;
    for (var i = 0; i < last; i += 2) {
      var ax = joints[i], ay = joints[i + 1];
      var bx = joints[i + 2], by = joints[i + 3];
      final d = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
      if (d == 0) continue;
      final vx = (bx - ax) / d * half, vy = (by - ay) / d * half;
      // Less of a turn than this leaves no gap worth speaking of.
      if (ux * vx + uy * vy < 0.9 * half * half && (i > 0 || isClosed)) {
        _addDisc(ax, ay, half);
      }
      ux = vx;
      uy = vy;
      if (i == 0) {
        ax -= reach * vx;
        ay -= reach * vy;
      }
      if (i + 2 == last) {
        bx += reach * vx;
        by += reach * vy;
      }
      _add(ax - vy, ay + vx, ax + vy, ay - vx);
      _add(ax + vy, ay - vx, bx + vy, by - vx);
      _add(bx + vy, by - vx, bx - vy, by + vx);
      _add(bx - vy, by + vx, ax - vy, ay + vx);
    }
  }

  /// An octagon as large as the disc would be.
  void _addDisc(double x, double y, double radius) {
    final r = 1.053 * radius, c = r * 0.38268343, s = r * 0.92387953;
    _add(x + s, y - c, x + s, y + c);
    _add(x + s, y + c, x + c, y + s);
    _add(x + c, y + s, x - c, y + s);
    _add(x - c, y + s, x - s, y + c);
    _add(x - s, y + c, x - s, y - c);
    _add(x - s, y - c, x - c, y - s);
    _add(x - c, y - s, x + c, y - s);
    _add(x + c, y - s, x + s, y - c);
  }
}

/// What a drawing has on it of a bundle of parallel lines.
final class _Lines {
  _Lines._(this._at, this._first);

  /// What the shapes made up of [chords] have in them of the lines that run [along]
  /// x, which is 0, or y.
  factory _Lines.through(_Chords chords, int along, {required bool evenOdd}) {
    final xy = chords.xy, n = chords.length, across = 1 - along;
    final first = Int32List(count + 1);
    for (var i = 0; i < n; i += 4) {
      final a = xy[i + across], b = xy[i + 2 + across];
      final end = _after(math.max(a, b));
      for (var k = _after(math.min(a, b)); k < end; k++) {
        first[k + 1]++;
      }
    }
    for (var k = 0; k < count; k++) {
      first[k + 1] += first[k];
    }

    // Where each line is crossed, in order, and which way.
    final at = Float64List(first[count]), turn = Int8List(first[count]);
    final next = Int32List(count)..setRange(0, count, first);
    for (var i = 0; i < n; i += 4) {
      final x = xy[i + along], dx = xy[i + 2 + along] - x;
      // As they are, or two chords could disagree over a line where they meet.
      final a = xy[i + across], b = xy[i + 2 + across];
      final end = _after(math.max(a, b));
      for (var k = _after(math.min(a, b)); k < end; k++) {
        final j = next[k]++;
        at[j] = x + dx * ((k + 0.5) * apart - a) / (b - a);
        turn[j] = b > a ? 1 : -1;
      }
    }
    for (var k = 0; k < count; k++) {
      _sort(at, turn, first[k], first[k + 1]);
    }

    final ink = _Ink(first[count]);
    for (var k = 0; k < count; k++) {
      var winding = 0;
      for (var j = first[k]; j < first[k + 1]; j++) {
        final before = evenOdd ? winding.isOdd : winding != 0;
        winding += turn[j];
        if ((evenOdd ? winding.isOdd : winding != 0) != before) ink.add(at[j]);
      }
      ink.finish(k);
    }
    return ink.lines;
  }

  /// Puts what is in [at] and [turn] between [from] and [to] in order, by the first.
  static void _sort(Float64List at, Int8List turn, int from, int to) {
    // There are a handful as a rule, which are best put in one by one. In a scribble
    // there may be thousands, and those get near their places in longer steps first.
    final n = to - from;
    for (var step = n > 40 ? n ~/ 2 : 1; step > 0; step = step * 5 ~/ 11) {
      for (var i = from + step; i < to; i++) {
        final here = at[i], way = turn[i];
        var j = i;
        for (; j >= from + step && at[j - step] > here; j -= step) {
          at[j] = at[j - step];
          turn[j] = turn[j - step];
        }
        at[j] = here;
        turn[j] = way;
      }
    }
  }

  static const int count = 48;
  static const double apart = 24 / count;

  /// The first of the lines that is not before [at].
  static int _after(double at) {
    final line = at / apart - 0.5;
    // In this order, for there may be anything in geometry made by hand.
    return line > 0
        ? line < count
            ? line.ceil()
            : count
        : 0;
  }

  /// Where on each line ink begins and ends, by turns.
  final Float64List _at;

  /// Where among those the ones of each line begin.
  final Int32List _first;

  /// How often ink begins or ends.
  int get ends => _at.length;

  /// How much ink there is on all of the lines.
  double get length {
    var sum = 0.0;
    for (var i = 0; i < _at.length; i += 2) {
      sum += _at[i + 1] - _at[i];
    }
    return sum;
  }

  /// The ink that is on neither of the two, on this, on the [other] or on both, as
  /// the bits of [which] have it.
  _Lines combined(_Lines other, int which) {
    final a = _at, b = other._at;
    final ink = _Ink(a.length + b.length);
    for (var k = 0; k < count; k++) {
      final a0 = _first[k], a1 = _first[k + 1];
      final b0 = other._first[k], b1 = other._first[k + 1];
      var i = a0, j = b0, isOn = 0;
      while (i < a1 || j < b1) {
        final at = j >= b1 || i < a1 && a[i] <= b[j] ? a[i++] : b[j++];
        final now = which >> ((i - a0) & 1 | ((j - b0) & 1) << 1) & 1;
        if (now == isOn) continue;
        isOn = now;
        ink.add(at);
      }
      ink.finish(k);
    }
    return ink.lines;
  }

  /// How much ink there is on both.
  double lengthSharedWith(_Lines other) {
    final a = _at, b = other._at;
    var sum = 0.0;
    for (var k = 0; k < count; k++) {
      final a1 = _first[k + 1], b1 = other._first[k + 1];
      var i = _first[k], j = other._first[k];
      while (i < a1 && j < b1) {
        final from = math.max(a[i], b[j]), to = math.min(a[i + 1], b[j + 1]);
        if (to > from) sum += to - from;
        a[i + 1] < b[j + 1] ? i += 2 : j += 2;
      }
    }
    return sum;
  }

  /// How far apart two edges may be and still pass for one.
  static const double _near = 0.4;

  /// How many of the [ends] the [other] has as well.
  int endsSharedWith(_Lines other) {
    final a = _at, b = other._at;
    var on = 0;
    for (var k = 0; k < count; k++) {
      final a1 = _first[k + 1], b1 = other._first[k + 1];
      var j = other._first[k];
      for (var i = _first[k]; i < a1; i++) {
        while (j < b1 && b[j] < a[i] - _near) {
          j++;
        }
        if (j < b1 && b[j] <= a[i] + _near) on++;
      }
    }
    return on;
  }
}

/// Collects where ink begins and ends, line by line.
final class _Ink {
  _Ink(int most) : _at = Float64List(most);

  final Float64List _at;
  final Int32List _first = Int32List(_Lines.count + 1);
  int _n = 0, _start = 0;

  /// Where two shapes meet there is nothing between them, and no edge either.
  static const double _nothing = 0.05;

  void add(double at) =>
      _n > _start && at - _at[_n - 1] < _nothing ? _n-- : _at[_n++] = at;

  void finish(int line) {
    // Whatever begins ends, unless it has no place on earth.
    if ((_n - _start).isOdd) _n--;
    _first[line + 1] = _start = _n;
  }

  _Lines get lines => _Lines._(Float64List.sublistView(_at, 0, _n), _first);
}
