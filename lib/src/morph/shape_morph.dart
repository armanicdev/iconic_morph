/// @docImport 'icon_morph.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_canvas.dart';
import '../icon_contour.dart';
import '../icon_controller.dart';
import '../icon_geometry.dart';
import '../icon_image.dart';
import '../ink.dart';
import '../motion.dart';
import '../playback.dart';
import '../polybezier.dart';
import '../stroke_taper.dart';
import 'morph_cache.dart';
import 'shape_blend.dart';
import 'shape_figure.dart';
import 'shape_ink.dart';

/// How a shape morph pairs up two icons, and how it is timed.
///
/// The defaults suit any two related icons. Reach for [pairs] when what becomes
/// what is a design decision, and for [curve] to change the feel.
@immutable
class ShapeMorphSpec {
  /// A spec with the given settings.
  const ShapeMorphSpec({
    this.pairs = const <(Offset, Offset)>[],
    this.autoPair = true,
    this.samples = 48,
    this.stillTolerance = 0.25,
    this.outShare = 0.55,
    this.inStart = 0.45,
    this.stagger = 0.08,
    this.exitFadeStart = 0.6,
    this.curve = IconicEase.snap,
    this.colorCurve,
  }) : assert(samples >= 2, 'a line needs two ends'),
       assert(
         outShare > 0 && outShare <= 1,
         'outShare is a share of the clock',
       ),
       assert(inStart >= 0 && inStart < 1, 'inStart is a point on the clock');

  /// Pairings you want made, as `(from, to)` points on the 24-unit box. Each
  /// picks the remaining part whose balance point is nearest.
  ///
  /// ```dart
  /// pairs: [(Offset(12, 16.3), Offset(12, 16))] // the smile becomes the dot
  /// ```
  final List<(Offset, Offset)> pairs;

  /// Whether to pair up everything [pairs] leaves over. If not, that leaves and
  /// arrives on its own.
  ///
  /// Like is matched with like, so that parts travel as little as possible and the
  /// icon stays balanced as they do. What has most of its ink in the same place in
  /// both icons does not travel at all. An outline fills in, or empties, where it is.
  /// One that is only interrupted in the other icon, to let a slash through, opens a
  /// gap. And of a solid that is cut or opened, such as a bell that is muted or a
  /// padlock, only what is different fades.
  final bool autoPair;

  /// How many points [ShapeMorphPair.from] and [ShapeMorphPair.to] report. The
  /// morph itself blends curves and does not sample.
  final int samples;

  /// How far apart two parts may lie, in viewBox units, and still count as the
  /// same part, which then holds still, or eases over that distance. It is too
  /// little to mistake one feature for another.
  final double stillTolerance;

  /// The share of the clock by which parts with no partner are gone.
  final double outShare;

  /// The point on the clock at which parts with no counterpart start to arrive.
  /// Overlapping the two keeps it one gesture rather than two in a row.
  final double inStart;

  /// Delay from one leaving or arriving part to the next, as a share of the time
  /// they all have to do it in.
  final double stagger;

  /// The point in a part's exit at which it starts to dissolve.
  final double exitFadeStart;

  /// The clock everything keeps. The default is a spring: it moves at once, as
  /// though the tap had pushed it, and settles softly.
  final Curve curve;

  /// A clock of its own for the colour, or null to keep time with [curve]. An
  /// earlier one announces a verdict while the shape is still turning into it.
  final Curve? colorCurve;

  List<Object?> get _settings => <Object?>[
    ...pairs,
    autoPair,
    samples,
    stillTolerance,
    outShare,
    inStart,
    stagger,
    exitFadeStart,
    ...keysOf(curve),
    ...keysOf(colorCurve),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShapeMorphSpec && listEquals(other._settings, _settings);

  @override
  int get hashCode => Object.hashAll(_settings);
}

/// A part of the first icon and the part of the second it becomes.
class ShapeMorphPair {
  ShapeMorphPair._(
    this.source,
    this.target,
    this._samples,
    this._lines, {
    List<LineBlend> closing = const <LineBlend>[],
    List<LineBlend> opening = const <LineBlend>[],
    List<LineBlend> holes = const <LineBlend>[],
    PathFillType rule = PathFillType.nonZero,
    bool swells = false,
  }) : _closing = closing,
       _opening = opening,
       _holes = holes,
       _rule = rule,
       _swells = swells,
       _change = _Change.bends;

  /// Two parts of which nothing moves.
  ShapeMorphPair._still(this.source, this.target, this._samples, this._change)
    : _lines = const <LineBlend>[],
      _closing = const <LineBlend>[],
      _opening = const <LineBlend>[],
      _holes = const <LineBlend>[],
      _rule = PathFillType.nonZero,
      _swells = false;

  factory ShapeMorphPair._between(IconPiece a, IconPiece b, int samples) {
    if (!a.ink.fill && !b.ink.fill) {
      return ShapeMorphPair._(a, b, samples, <LineBlend>[
        LineBlend.between(a.outline.curve, b.outline.curve),
      ]);
    }
    var from = Figure.of(a), to = Figure.of(b);
    // A line that becomes its own silhouette swells into it. There is nothing
    // between its ends to flood.
    final swells = to.isSilhouetteOf(a) || from.isSilhouetteOf(b);
    if (swells) {
      a.ink.fill ? to = Figure.thread(b) : from = Figure.thread(a);
    }

    // Edge to edge, then hole to hole, and then whatever else there is.
    LineBlend between(Polybezier c, Polybezier d) =>
        LineBlend.between(c, d, keepDirection: true);
    final lines = <LineBlend>[between(from.edge, to.edge)];
    final closing = <LineBlend>[], opening = <LineBlend>[];
    void match(List<Polybezier> here, List<Polybezier> there) {
      final partner = PieceMatcher.assign(<List<double>>[
        for (final c in here)
          <double>[
            for (final d in there)
              (from.carry(c.centroid, to) - d.centroid).distance +
                  PieceMatcher.unlike(c.length, d.length),
          ],
      ]);
      // What has no partner closes, or opens, in its place in the shape and goes
      // along with that.
      for (final (i, c) in here.indexed) {
        partner[i] < 0
            ? closing.add(LineBlend.toPoint(c, from.carry(c.centroid, to)))
            : lines.add(between(c, there[partner[i]]));
      }
      for (final (j, d) in there.indexed) {
        if (partner.contains(j)) continue;
        opening.add(LineBlend.toPoint(d, to.carry(d.centroid, from)).reversed);
      }
    }

    match(from.holes, to.holes);
    final holes = <LineBlend>[...lines.skip(1), ...closing, ...opening];
    match(from.others, to.others);
    // Set running the right way, contours look the same under either rule, but
    // for those that cross the edge. There the rule is part of the drawing.
    bool crosses(IconPiece piece, Figure figure, {required bool evenOdd}) =>
        piece.ink.evenOdd == evenOdd && figure.isPatched;
    final cut =
        crosses(a, from, evenOdd: true) || crosses(b, to, evenOdd: true);
    final join =
        crosses(a, from, evenOdd: false) || crosses(b, to, evenOdd: false);
    return ShapeMorphPair._(
      a,
      b,
      samples,
      lines,
      closing: closing,
      opening: opening,
      holes: cut || join ? const <LineBlend>[] : holes,
      rule: cut && !join ? PathFillType.evenOdd : PathFillType.nonZero,
      swells: swells,
    );
  }

  /// The part as the first icon draws it.
  final IconPiece source;

  /// The part as the second icon draws it.
  final IconPiece target;

  /// The contours both have, the outline first.
  final List<LineBlend> _lines;

  /// Those only [source] has, which close to a point, and those only [target]
  /// has, which open from one.
  final List<LineBlend> _closing, _opening;

  /// Those of all of them that are holes, if nothing else is in their way.
  final List<LineBlend> _holes;

  /// The same, if one gets anywhere on the way that it does not belong and would
  /// turn into ink there. Then they have to be cut out, lot by lot.
  late final List<List<LineBlend>> _lots = LineBlend.lotsOf(
    _holes,
    _lines.first,
  );

  /// Whether a line becomes a solid by swelling, rather than by flooding.
  final bool _swells;

  final _Change _change;

  /// Whether a single straight line becomes a solid, or the other way round.
  late final bool _isBar = () {
    if (source.ink.fill == target.ink.fill) return false;
    final line = (source.ink.fill ? target : source).outline;
    return !line.isClosed && line.curve.segments == 1;
  }();

  late final LineBlend _outline =
      _lines.isEmpty
          ? LineBlend.between(source.outline.curve, target.outline.curve)
          : _lines.first;

  /// How the inside is told from the outside on the way.
  final PathFillType _rule;
  final int _samples;

  /// Points along the outline of [source], each the partner of the one at the
  /// same place in [to].
  late final List<Offset> from = LineBlend.pointsOf(
    _outline,
    _samples,
    end: false,
  );

  /// Points along the outline of [target].
  late final List<Offset> to = LineBlend.pointsOf(
    _outline,
    _samples,
    end: true,
  );

  /// Paints the part at the moment [t], [move] of the way across. A spring may
  /// take it beyond either end, and back.
  void _paint(Canvas canvas, Paint pen, double t, double move) {
    // At either end it is the part as its own icon draws it. And so near one that
    // nothing but a rounding error is left of a handle, too: there it points
    // anywhere, and a line would follow it.
    if (t <= 0 || move.abs() < 1e-5) return source.paint(canvas, pen);
    if (t >= 1 || (1 - move).abs() < 1e-5) return target.paint(canvas, pen);

    final a = source.ink, b = target.ink;
    final u = move.clamp(0.0, 1.0);
    double mix(double from, double to) => from + (to - from) * u;

    // A fill floods in or drains out as an outline becomes a solid, while the
    // stroke it no longer needs thins away.
    final solid = switch ((a.fill, b.fill)) {
      (false, false) => 0.0,
      (true, false) when !_swells => a.opacity * _flooded(1 - u),
      (false, true) when !_swells => b.opacity * _flooded(u),
      _ => mix(a.opacity, b.opacity),
    };
    if (solid > 0 && _lots.isNotEmpty) {
      drawCut(
        canvas,
        pen,
        (path) => _lines.first.appendAt(path, move),
        _lots.map(
          (lot) => (path) {
            for (final hole in lot) {
              hole.appendAt(path, move);
            }
          },
        ),
        alpha: solid,
      );
    } else if (solid > 0) {
      final shape = scratchPath()..fillType = _rule;
      for (final line in _lines.followedBy(_closing).followedBy(_opening)) {
        line.appendAt(shape, move);
      }
      drawInk(canvas, shape, pen, style: PaintingStyle.fill, alpha: solid);
    }
    final before = a.stroke ? a.weight : 0.0, after = b.stroke ? b.weight : 0.0;
    void stroke(List<LineBlend> lines, double weight) {
      if (lines.isEmpty) return;
      drawLineBetween(
        canvas,
        IconGeometry.grid,
        pen,
        _isBar ? a.forBar : a,
        _isBar ? b.forBar : b,
        u,
        (path) {
          for (final line in lines) {
            line.appendAt(path, move);
          }
        },
        alpha: mix(a.opacity, b.opacity),
        width: pen.strokeWidth * weight,
      );
    }

    stroke(_lines, mix(before, after));
    // Drawn at full weight, what is still no more than a point would be a dot.
    stroke(_closing, mix(before, 0));
    stroke(_opening, mix(0, after));
  }

  /// By when a solid that comes up in an outline is all there.
  static const double _full = 0.7;

  static double _flooded(double u) => math.min(1, u / _full);

  /// The ink there is half way from a solid to another, or from a line to another,
  /// the lines at either end being [pens] units wide.
  InkMap _halfWay((double, double) pens) {
    final a = source.ink, b = target.ink;
    if (!a.fill) {
      return InkMap.along(
        _lines.map((line) => (line.halfWay, line.isClosed)),
        (pens.$1 * a.weight + pens.$2 * b.weight) / 2,
        a.cap,
      );
    }
    InkMap within(Iterable<LineBlend> lines) => InkMap.within(
      lines.map((line) => line.halfWay),
      evenOdd: _rule == PathFillType.evenOdd,
    );
    return _holes.isEmpty
        ? within(_lines.followedBy(_closing).followedBy(_opening))
        : _holes
            .map((hole) => within(<LineBlend>[hole]))
            .fold(within(_lines.take(1)), (ink, hole) => ink - hole);
  }
}

/// How one part becomes another.
enum _Change {
  /// Its outline bends into the other's.
  bends,

  /// It stays where it is, and the other comes up around it.
  fillsIn,

  /// The same the other way round: it goes, and what it was drawn over is left.
  empties,

  /// It dissolves into the other, and what the two have in common stays.
  dissolves,
}

/// The parts of which nothing moves, but which turn into others where they are.
final class _Dissolve {
  _Dissolve(this.change, Iterable<ShapeMorphPair> pairs)
    : _goes = _drawnAs(pairs.map((pair) => pair.source).toSet()),
      _comes = _drawnAs(pairs.map((pair) => pair.target).toSet());

  /// What there is of each kind among [pairs].
  static List<_Dissolve> among(List<ShapeMorphPair> pairs) => <_Dissolve>[
    for (final change in _Change.values)
      if (change != _Change.bends &&
          pairs.any((pair) => pair._change == change))
        _Dissolve(change, pairs.where((pair) => pair._change == change)),
  ];

  final _Change change;
  final List<(Ink, Path)> _goes, _comes;

  /// [parts] in as few drawings as show them the way they are in their icon. Lines
  /// of one ink are one, or the soft edges of two would show where they meet, and
  /// so are the figures of one shape.
  static List<(Ink, Path)> _drawnAs(Iterable<IconPiece> parts) {
    final together = <Object, List<IconPiece>>{};
    for (final part in parts) {
      final whole = part.ink.fill ? part.shape : part.ink;
      (together[whole] ??= <IconPiece>[]).add(part);
    }
    return <(Ink, Path)>[
      for (final parts in together.values)
        (
          parts.first.ink,
          parts.fold(
            Path()..fillType = parts.first.ink.fillType,
            (path, part) => path..addPath(part.path, Offset.zero),
          ),
        ),
    ];
  }

  /// What all of it takes up on the canvas, but for the width of the lines.
  late final Rect _box = _goes
      .followedBy(_comes)
      .map((drawing) => drawing.$2.getBounds())
      .reduce((a, b) => a.expandToInclude(b));

  /// The heaviest line in it, to that of the icon.
  late final double _heaviest = _goes
      .followedBy(_comes)
      .map((drawing) => drawing.$1.stroke ? drawing.$1.weight : 0.0)
      .reduce(math.max);

  void paint(Canvas canvas, Paint pen, double move) {
    final there = switch (change) {
      _Change.fillsIn => ShapeMorphPair._flooded(move),
      _Change.empties => 1 - ShapeMorphPair._flooded(1 - move),
      _ => move,
    };
    void draw(List<(Ink, Path)> parts, double alpha) {
      for (final (ink, path) in parts) {
        ink.paint(canvas, path, pen, alpha: alpha);
      }
    }

    if (there <= 0) return draw(_goes, 1);
    if (there >= 1) return draw(_comes, 1);
    dissolve(
      canvas,
      // However sharp its corners, a line reaches no further than twice its width.
      _box.inflate(1 + 2 * _heaviest * pen.strokeWidth),
      pen,
      comes: () => draw(_comes, there),
      goes: () => draw(_goes, 1 - there),
    );
  }
}

/// A part that is the same in both icons but for gaps in one of them, such as
/// an outline interrupted to let a slash through. It stays where it is while
/// the gaps open or close.
///
/// It is not among the pairs, so a painter of your own has to draw it as well:
/// [whole] as long as the gaps are closed, and [parts] once they are open.
class ShapeMorphGap {
  ShapeMorphGap._(this.whole, this.parts, this._line, {required this.opens});

  /// The part without its gaps.
  final IconPiece whole;

  /// What is left of it with them.
  final List<IconPiece> parts;

  /// Whether the gaps open over the morph, rather than close.
  final bool opens;

  final LineGaps _line;

  void _paint(Canvas canvas, Paint pen, double t, double move) {
    if (t <= 0 || t >= 1) {
      if (opens == (t <= 0)) return whole.paint(canvas, pen);
      for (final part in parts) {
        part.paint(canvas, pen);
      }
      return;
    }
    // The gaps leave room for whatever crosses them, so they are open by the time
    // it comes and close once it has gone. In between there is time to see to
    // what little else is different.
    const opened = 0.65;
    final u = opens ? move : 1 - move;
    final open = (u / opened).clamp(0.0, 1.0);
    final eased = ((u - opened) / (1 - opened)).clamp(0.0, 1.0);
    // The ends there are belong to the parts.
    parts.first.ink.line(
      canvas,
      pen,
      (path) => _line.appendAt(path, open, eased),
      alpha: whole.opacity,
    );
  }
}

/// Works out what becomes of every part. Each step takes what it can explain out of
/// [sources] and [targets], and leaves the rest to the next.
final class _Planner {
  _Planner(this.from, this.to, this.spec);

  final IconGeometry from, to;
  final ShapeMorphSpec spec;

  /// The parts of either icon that nothing has been found for yet.
  late final List<IconPiece> sources = List<IconPiece>.of(from.pieces);
  late final List<IconPiece> targets = List<IconPiece>.of(to.pieces);

  /// How wide the lines of either are.
  late final (double, double) _pens = (from.strokeWidth, to.strokeWidth);

  final List<IconPiece> _still = <IconPiece>[];
  final List<ShapeMorphPair?> _shifts = <ShapeMorphPair?>[];
  final List<ShapeMorphGap> _gaps = <ShapeMorphGap>[];
  final List<ShapeMorphPair> _pairs = <ShapeMorphPair>[];

  ShapeMorphGeometry plan() {
    // Every part of the one is weighed up against every part of the other. No icon
    // has so many that this would take long, and if one does, any will do.
    final isCrowd = sources.length * targets.length > PieceMatcher.crowd;
    if (!isCrowd) _findStill();
    for (final (a, b) in spec.pairs) {
      if (sources.isEmpty || targets.isEmpty) break;
      _pair(_nearest(sources, a), _nearest(targets, b));
    }
    if (spec.autoPair && isCrowd) {
      while (sources.isNotEmpty && targets.isNotEmpty) {
        _pair(sources.first, targets.first);
      }
    } else if (spec.autoPair) {
      // What is left of a line may be anything that lies on it, but for a dash, which
      // may well have nothing to do with it. Some sets draw it a little smaller than
      // the whole. Then it takes more of it to tell.
      _findGaps(spec.stillTolerance, 1 / 8);
      _findGaps(6 * spec.stillTolerance, 1 / 2);
      _findKin(0.7);
      // Of an outline that is divided up, each compartment may be a solid in the other
      // icon. That has less in common with it than all of them together.
      if (sources.followedBy(targets).any((part) => part.ink.fill)) {
        _findKin(0.4);
      }
      // Better a line that is not all accounted for than none.
      _findGaps(spec.stillTolerance, 1 / 8, inFull: false);
      final a = List<IconPiece>.of(sources), b = List<IconPiece>.of(targets);
      for (final (i, j) in PieceMatcher(a, b).match()) {
        _pair(a[i], b[j]);
      }
    }
    return ShapeMorphGeometry._(
      still: _still,
      shifts: _shifts,
      gaps: _gaps,
      pairs: _pairs,
      exits: sources,
      enters: targets,
      from: from,
      to: to,
    );
  }

  final Map<(IconPiece, IconPiece), ShapeMorphPair> _bent =
      <(IconPiece, IconPiece), ShapeMorphPair>{};

  ShapeMorphPair _bend(IconPiece a, IconPiece b) =>
      _bent[(a, b)] ??= ShapeMorphPair._between(a, b, spec.samples);

  void _pair(IconPiece a, IconPiece b) => _take(_bend(a, b));

  void _take(ShapeMorphPair pair) {
    _pairs.add(pair);
    sources.remove(pair.source);
    targets.remove(pair.target);
  }

  /// Finds what is the same in both.
  void _findStill() => sources.removeWhere((a) {
    var likest = _Likeness.none;
    var at = 0;
    for (var i = 0; i < targets.length; i++) {
      final likeness = _compare(a, targets[i], spec.stillTolerance);
      if (likeness.index <= likest.index) continue;
      likest = likeness;
      at = i;
    }
    if (likest == _Likeness.none) return false;
    final b = targets.removeAt(at);
    _still.add(b);
    _shifts.add(likest == _Likeness.same ? null : _bend(a, b));
    return true;
  });

  /// Finds the lines of one icon that the other has the remains of. These come to the
  /// share [least] of the line, and lie within [tolerance] of it.
  void _findGaps(double tolerance, double least, {bool inFull = true}) {
    for (final opens in const <bool>[true, false]) {
      final (wholes, parts) = opens ? (sources, targets) : (targets, sources);
      final (pen, partPen) = opens ? _pens : (_pens.$2, _pens.$1);
      wholes.removeWhere((whole) {
        if (whole.ink.fill) return false;
        final curve = whole.outline.curve;
        // An outline that closes has no ends of its own to compare.
        final ends = !curve.isClosed;
        final maybe = <IconPiece>[
          for (final part in parts)
            if (_sameInk(part.ink, whole.ink, ends: ends) &&
                LineGaps.isInReach(curve, part.outline.curve, tolerance))
              part,
        ];
        bool isEnough(Iterable<IconPiece> parts) =>
            parts.fold(0.0, (sum, part) => sum + part.length) >=
            least * whole.length;
        if (!isEnough(maybe)) return false;
        final found = LineGaps.find(
          curve,
          maybe.map((part) => part.outline.curve),
          tolerance,
        );
        if (found == null) return false;
        final (line, curves) = found;
        final remains = <IconPiece>[
          for (final part in maybe)
            if (curves.contains(part.outline.curve)) part,
        ];
        if (!isEnough(remains)) return false;
        // More of the line may be left than these, say as a stretch of another. That
        // must not vanish while the gaps open.
        late final ink = InkMap.of(whole, pen);
        final others = parts.where(
          (part) =>
              inFull &&
              !remains.contains(part) &&
              part.length > whole.length / 16 &&
              InkMap.of(part, partPen).edgeSharedWith(ink) > 0.35,
        );
        if (others.isNotEmpty) {
          for (final part in remains.followedBy(others)) {
            _belong.add(opens ? (whole, part) : (part, whole));
          }
          return false;
        }
        remains.forEach(parts.remove);
        _gaps.add(ShapeMorphGap._(whole, remains, line, opens: opens));
        return true;
      });
    }
  }

  /// What lies on a line that there is no telling the gaps of, and that line.
  final Set<(IconPiece, IconPiece)> _belong = <(IconPiece, IconPiece)>{};

  /// Finds what has most of its ink in the same place in both. A solid is taken for a
  /// part of it that has [least] of the edges in common with another.
  void _findKin(double least) {
    for (final kin in Kin.among(
      sources,
      targets,
      _pens,
      least: least,
      belong: _belong,
    )) {
      final goes = kin.goes, comes = kin.comes;
      if (_mayBend.any(
        (other) =>
            listEquals(other.goes, goes) && listEquals(other.comes, comes),
      )) {
        continue;
      }
      InkMap half() => PieceMatcher(goes, comes)
          .match()
          .map((pair) => _bend(goes[pair.$1], comes[pair.$2])._halfWay(_pens))
          .reduce((a, b) => a | b);
      if (kin.isMixed || kin.isMessy(half())) {
        final change =
            kin.fillsIn
                ? _Change.fillsIn
                : kin.empties
                ? _Change.empties
                : _Change.dissolves;
        for (final (a, b) in kin.couples) {
          _take(ShapeMorphPair._still(a, b, spec.samples, change));
        }
      } else if (kin.isOne) {
        _pair(goes.single, comes.single);
      } else {
        _mayBend.add(kin);
      }
    }
  }

  /// Kin that nothing is wrong with, and that may yet be matched otherwise.
  final List<Kin> _mayBend = <Kin>[];

  /// Whether two pieces are the same drawing, or nearly: give or take
  /// [tolerance].
  static _Likeness _compare(IconPiece a, IconPiece b, double tolerance) {
    if (a.contours.length != b.contours.length || !_sameInk(a.ink, b.ink)) {
      return _Likeness.none;
    }
    var least = _Likeness.same;
    final left = List<IconContour>.of(b.contours);
    for (final c in a.contours) {
      var likest = _Likeness.none;
      var at = 0;
      for (var i = 0; i < left.length; i++) {
        final likeness = _compareLines(c, left[i], tolerance);
        if (likeness.index <= likest.index) continue;
        likest = likeness;
        at = i;
      }
      if (likest == _Likeness.none) return likest;
      if (likest == _Likeness.near) least = likest;
      left.removeAt(at);
    }
    return least;
  }

  /// Whether two parts are inked alike, down to the [ends] of their lines if those
  /// matter.
  static bool _sameInk(Ink a, Ink b, {bool ends = true}) =>
      a.fill == b.fill &&
      a.stroke == b.stroke &&
      a.opacity == b.opacity &&
      (!a.fill || a.evenOdd == b.evenOdd) &&
      (!a.stroke ||
          (!ends || a.cap == b.cap) &&
              a.join == b.join &&
              (a.weight - b.weight).abs() <= 0.05);

  static _Likeness _compareLines(
    IconContour a,
    IconContour b,
    double tolerance,
  ) {
    final p = a.bounds, q = b.bounds;
    if (a.isClosed != b.isClosed ||
        (p.left - q.left).abs() > tolerance ||
        (p.top - q.top).abs() > tolerance ||
        (p.right - q.right).abs() > tolerance ||
        (p.bottom - q.bottom).abs() > tolerance) {
      return _Likeness.none;
    }
    final (c, d) = LineBlend.align(a.curve, b.curve);
    if (c.isNear(d, math.min(rounding, tolerance))) return _Likeness.same;
    const probe = 24;
    final x = c.roughSample(probe), y = d.roughSample(probe);
    for (var i = 0; i < probe; i++) {
      final dx = x[2 * i] - y[2 * i], dy = x[2 * i + 1] - y[2 * i + 1];
      if (dx * dx + dy * dy > tolerance * tolerance) return _Likeness.none;
    }
    return _Likeness.near;
  }

  static IconPiece _nearest(List<IconPiece> pieces, Offset anchor) =>
      pieces.reduce(
        (a, b) =>
            (b.centroid - anchor).distanceSquared <
                    (a.centroid - anchor).distanceSquared
                ? b
                : a,
      );
}

/// How much two parts have in common, from the least to the most.
enum _Likeness { none, near, same }

/// A shape morph worked out: what holds still, what becomes what, what leaves
/// and what arrives. That happens once for a pair of icons and a spec, however
/// many widgets show them. A [ShapeMorphPainter] paints it.
@immutable
class ShapeMorphGeometry {
  ShapeMorphGeometry._({
    required this.still,
    required List<ShapeMorphPair?> shifts,
    required this.gaps,
    required this.pairs,
    required this.exits,
    required this.enters,
    required this.from,
    required this.to,
  }) : _shifts = shifts;

  /// The parts both icons have, as the second draws them. They hold still, but
  /// for one that the first draws a hair differently: that eases over.
  final List<IconPiece> still;

  /// How each of [still] does so, or null where the two are the same to the last
  /// digit that shows.
  final List<ShapeMorphPair?> _shifts;

  /// The parts that hold still too, but for a stretch that opens or closes.
  final List<ShapeMorphGap> gaps;

  /// The parts that become each other. One may be in several pairs, if it takes the
  /// place of several: a solid that of the lines it is drawn over, say.
  final List<ShapeMorphPair> pairs;

  /// The parts only the first icon has.
  final List<IconPiece> exits;

  /// The parts only the second icon has.
  final List<IconPiece> enters;

  /// The first icon.
  final IconGeometry from;

  /// The second icon.
  final IconGeometry to;

  /// Those of [pairs] that dissolve where they are, and those that move.
  late final List<_Dissolve> _dissolves = _Dissolve.among(pairs);
  late final List<ShapeMorphPair> _moving = <ShapeMorphPair>[
    for (final pair in pairs)
      if (pair._change == _Change.bends) pair,
  ];

  /// Edge of the square box the morph is laid out on.
  double get viewBox => to.viewBox;

  /// How wide the lines are at either end. An icon without any leaves that to the
  /// other.
  late final (double, double) _widths = () {
    bool hasLines(IconGeometry icon) => icon.pieces.any((p) => p.ink.stroke);
    final a = from.strokeWidth, b = to.strokeWidth;
    if (!hasLines(from)) return (b, b);
    return hasLines(to) ? (a, b) : (a, a);
  }();

  static final MorphCache<ShapeMorphSpec, ShapeMorphGeometry> _made =
      MorphCache<ShapeMorphSpec, ShapeMorphGeometry>();

  /// Works out the morph from [from] to [to] under [spec], or finds it if that
  /// has been done.
  static ShapeMorphGeometry build(
    IconGeometry from,
    IconGeometry to,
    ShapeMorphSpec spec,
  ) => _made.find(from, to, spec, _Planner(from, to, spec).plan);
}

/// Paints a [ShapeMorphGeometry], repainting as [animation] moves.
///
/// [IconicShapeMorph] manages one for you. Use it in a [CustomPaint] with your
/// own controller when the morph is one part of a larger glyph with states of
/// its own.
class ShapeMorphPainter extends CustomPainter {
  /// Paints [geometry] at the moment [animation] says.
  ///
  /// The parts that move go from [color] to [colorEnd], and those that hold
  /// still from [chromeColor] to [chromeColorEnd]. Whatever is left out follows
  /// the ones before it.
  ShapeMorphPainter({
    required this.geometry,
    required this.animation,
    required this.color,
    Color? colorEnd,
    Color? chromeColor,
    Color? chromeColorEnd,
    this.spec = const ShapeMorphSpec(),
    this.strokeWidth,
    this.reverse = false,
  }) : colorEnd = colorEnd ?? color,
       chromeColor = chromeColor ?? color,
       chromeColorEnd = chromeColorEnd ?? colorEnd ?? color,
       super(repaint: animation);

  /// The morph to paint.
  final ShapeMorphGeometry geometry;

  /// The clock: 0 is the first icon, 1 the second, whichever way it runs.
  final Animation<double> animation;

  /// Colour of the moving parts at the start.
  final Color color;

  /// Colour of the moving parts at the end.
  final Color colorEnd;

  /// Colour of the still parts at the start.
  final Color chromeColor;

  /// Colour of the still parts at the end.
  final Color chromeColorEnd;

  /// The timing; the spec [geometry] was built with.
  final ShapeMorphSpec spec;

  /// Stroke width on a 24-unit box, or null for the icons' own.
  final double? strokeWidth;

  /// Whether the clock is running backwards, so that the change still sets off
  /// fast and settles softly in the direction it is seen to go.
  final bool reverse;

  late final Paint _pen = geometry.to.pen(color)..style = PaintingStyle.stroke;

  double _along(Curve curve, double t) =>
      reverse ? 1 - curve.at(1 - t) : curve.at(t);

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value.clamp(0.0, 1.0);
    final box = geometry.viewBox;
    canvas.save();
    layOnBox(canvas, size, box);
    if (t <= 0 && color == chromeColor) {
      // At either end it is simply that icon, drawn as that icon is.
      _paintWhole(canvas, geometry.from, color);
    } else if (t >= 1 && colorEnd == chromeColorEnd) {
      _paintWhole(canvas, geometry.to, colorEnd);
    } else {
      final colors = _along(spec.colorCurve ?? spec.curve, t).clamp(0.0, 1.0);
      final still = _alphaOf(chromeColor, chromeColorEnd, colors);
      final moving = _alphaOf(color, colorEnd, colors);
      void fade(double alpha, VoidCallback draw) =>
          alpha < 1
              ? drawAsOne(
                canvas,
                box,
                color.withValues(alpha: alpha),
                (_) => draw(),
              )
              : draw();
      void parts({bool still = true, bool moving = true}) =>
          _paintParts(canvas, t, colors, still: still, moving: moving);
      // All of it fades as one. What is to come out fainter than the rest does so
      // by itself first.
      final most = math.max(still, moving);
      fade(most, () {
        if (still == moving) return parts();
        fade(still / most, () => parts(moving: false));
        fade(moving / most, () => parts(still: false));
      });
    }
    canvas.restore();
  }

  static double _alphaOf(Color from, Color to, double u) {
    final alpha = from.a + (to.a - from.a) * u;
    // To the step a screen can show.
    return (alpha * 255).round() / 255;
  }

  void _paintWhole(Canvas canvas, IconGeometry icon, Color color) =>
      icon.paint(canvas, icon.pen(color, strokeWidth));

  /// Paints the parts that hold still, those that are moving or both of them, as
  /// they are at the moment [t], in colours that are [colors] of the way across.
  /// How translucent those are is left to the caller.
  void _paintParts(
    Canvas canvas,
    double t,
    double colors, {
    required bool still,
    required bool moving,
  }) => drawTogether(canvas, _pen, () {
    // One clock for everything that moves. Two for the same distance argue; a
    // colour that runs ahead of it is another matter, and up to the spec.
    final move = _along(spec.curve, t);
    final (before, after) = geometry._widths;
    _pen.strokeWidth =
        strokeWidth ?? before + (after - before) * move.clamp(0.0, 1.0);
    void tint(Color from, Color to, double u) =>
        dip(canvas, _pen, Color.lerp(from, to, u)!.withValues(alpha: 1));

    if (still) {
      tint(chromeColor, chromeColorEnd, colors);
      for (var i = 0; i < geometry.still.length; i++) {
        final shift = geometry._shifts[i];
        shift == null
            ? geometry.still[i].paint(canvas, _pen)
            : shift._paint(canvas, _pen, t, move);
      }
      for (final gap in geometry.gaps) {
        gap._paint(canvas, _pen, t, move);
      }
    }
    if (!moving) return;

    tint(color, colorEnd, colors);
    for (final parts in geometry._dissolves) {
      parts.paint(canvas, _pen, move.clamp(0.0, 1.0));
    }
    for (final pair in geometry._moving) {
      pair._paint(canvas, _pen, t, move);
    }

    final out = (move / spec.outShare).clamp(0.0, 1.0);
    final n = geometry.exits.length;
    if (out < 1 && n > 0) {
      tint(color, colorEnd, 0);
      for (var i = 0; i < n; i++) {
        _paintExit(canvas, geometry.exits[i], _cascade(out, i, n));
      }
    }
    final into = ((move - spec.inStart) / (1 - spec.inStart)).clamp(0.0, 1.0);
    final m = geometry.enters.length;
    if (into > 0 && m > 0) {
      tint(color, colorEnd, 1);
      for (var i = 0; i < m; i++) {
        _paintEntry(canvas, geometry.enters[i], _cascade(into, i, m));
      }
    }
  });

  void _paintExit(Canvas canvas, IconPiece piece, double gone) {
    if (gone >= 1) return;
    if (gone <= 0) return piece.paint(canvas, _pen);
    if (piece.isFill) return _paintShrunk(canvas, piece, 1 - gone);
    final alpha = StrokeTaper.exitAlpha(
      gone,
      spec.exitFadeStart,
      piece.length,
      _pen.strokeWidth,
    );
    piece.paintRange(canvas, _pen, 0, 1 - gone, alpha: alpha);
  }

  void _paintEntry(Canvas canvas, IconPiece piece, double here) {
    if (here <= 0) return;
    if (here >= 1) return piece.paint(canvas, _pen);
    if (piece.isFill) return _paintShrunk(canvas, piece, here);
    piece.paintRange(
      canvas,
      _pen,
      0,
      here,
      alpha: StrokeTaper.emerge(here, StrokeTaper.kEndFade),
    );
  }

  /// A solid part has no line to draw back, so it comes and goes about its own
  /// centre.
  void _paintShrunk(Canvas canvas, IconPiece piece, double here) => piece
      .paintScaled(canvas, _pen, piece.centroid, 0.4 + 0.6 * here, alpha: here);

  /// The progress of the [i]th of [n] parts through a window they share, each
  /// setting off a little after the last. However many there are, every one
  /// keeps at least 40% of the window to move in.
  double _cascade(double t, int i, int n) {
    if (n <= 1) return t;
    final step = math.min(spec.stagger, 0.6 / (n - 1));
    return ((t - i * step) / (1 - (n - 1) * step)).clamp(0.0, 1.0);
  }

  @override
  bool shouldRepaint(ShapeMorphPainter old) =>
      !identical(old.geometry, geometry) ||
      old.color != color ||
      old.colorEnd != colorEnd ||
      old.chromeColor != chromeColor ||
      old.chromeColorEnd != chromeColorEnd ||
      old.strokeWidth != strokeWidth ||
      old.reverse != reverse ||
      old.spec != spec ||
      // A stopped animation never notifies, so a new value has to show here.
      old.animation.value != animation.value;
}

/// Morphs one icon into another in place: what the two share holds still, an
/// outline fills in or empties where it is, and each remaining part bends into its
/// counterpart.
///
/// Made for icons that are variations of each other: an outline and its solid
/// form, a padlock and the same one open, a frame whose mark changes, a menu and a
/// cross. For two that have little in common, see [IconicMorph].
///
/// ```dart
/// IconicShapeMorph.toggle(
///   off: 'assets/icons/heart.svg',
///   on: 'assets/icons/heart_solid.svg',
///   isOn: liked,
///   colorEnd: const Color(0xFFE11D48),
/// )
/// ```
///
/// Under reduced motion the second icon is simply shown.
class IconicShapeMorph extends StatefulWidget {
  /// Morphs [from] into [to]. Each is the path of an SVG asset, or SVG markup
  /// itself.
  const IconicShapeMorph(
    this.from,
    this.to, {
    super.key,
    this.spec = const ShapeMorphSpec(),
    this.size,
    this.color,
    this.colorEnd,
    this.chromeColor,
    this.chromeColorEnd,
    this.duration = IconMotion.shapeMorph,
    this.autoplay = true,
    this.reverse = false,
    this.scrub,
    this.controller,
    this.strokeWidth,
    this.semanticLabel,
    this.onEnd,
  }) : _isToggle = false;

  /// An icon with two states: [off], and [on] while [isOn] is true. It morphs
  /// whenever that changes, and turns round in mid-air if it changes back.
  ///
  /// The colours belong to the states: [color] and [chromeColor] to [off],
  /// [colorEnd] and [chromeColorEnd] to [on].
  const IconicShapeMorph.toggle({
    super.key,
    required String off,
    required String on,
    required bool isOn,
    this.spec = const ShapeMorphSpec(),
    this.size,
    this.color,
    this.colorEnd,
    this.chromeColor,
    this.chromeColorEnd,
    this.duration = IconMotion.shapeMorph,
    this.strokeWidth,
    this.semanticLabel,
    this.onEnd,
  }) : from = off,
       to = on,
       reverse = !isOn,
       autoplay = false,
       controller = null,
       scrub = null,
       _isToggle = true;

  /// The icon to start from.
  final String from;

  /// The icon to end on.
  final String to;

  /// What becomes what, and with what feel.
  final ShapeMorphSpec spec;

  /// Width and height, in logical pixels, or null for the size the surrounding
  /// [IconTheme] sets: 24, unless something says otherwise.
  final double? size;

  /// Colour of the moving parts at the start. Null takes it from what surrounds
  /// the icon: the [IconTheme] or the [DefaultTextStyle], whichever is closer.
  final Color? color;

  /// Colour of the moving parts at the end, or null to keep [color].
  final Color? colorEnd;

  /// Colour of the still parts at the start, or null for [color].
  final Color? chromeColor;

  /// Colour of the still parts at the end, or null for [colorEnd].
  final Color? chromeColorEnd;

  /// How long the morph takes.
  final Duration duration;

  /// Whether to morph as soon as both icons are ready. Otherwise the first one
  /// waits for [controller].
  final bool autoplay;

  /// Whether to play the morph backwards, from [to] to [from].
  ///
  /// Changing this on a morph that is already on screen turns it round from
  /// wherever it is. One that is only waiting for [controller] shows the icon it
  /// would now set off from. For an icon that stands for a state, see
  /// [IconicShapeMorph.toggle].
  final bool reverse;

  final bool _isToggle;

  /// Holds the morph at this point, 0..1, instead of playing it.
  ///
  /// Set back to null it carries on from there: to its end, or without
  /// [autoplay] back to the icon it waits on.
  final double? scrub;

  /// Plays the morph from outside. Stopping plays it back to the icon it starts
  /// from.
  final IconicAnimatedIconController? controller;

  /// Stroke width on a 24-unit box. Null takes the width each SVG was drawn
  /// with, easing from one to the other.
  final double? strokeWidth;

  /// What a screen reader calls the icon.
  final String? semanticLabel;

  /// Called each time a play reaches its end, though not one that was stopped
  /// or started over. Under reduced motion, or where one of the icons cannot be
  /// loaded, it is called when the play would have ended.
  final VoidCallback? onEnd;

  @override
  State<IconicShapeMorph> createState() => _IconicShapeMorphState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    describeIcons(
      properties,
      <String, String?>{'from': from, 'to': to},
      size: size,
      color: color,
      strokeWidth: strokeWidth,
      label: semanticLabel,
    );
    describeMorph(properties, isToggle: _isToggle, back: reverse, scrub: scrub);
  }
}

class _IconicShapeMorphState extends State<IconicShapeMorph>
    with
        SingleTickerProviderStateMixin<IconicShapeMorph>,
        IconRequests<IconicShapeMorph>,
        MotionPreference<IconicShapeMorph>,
        IconPlayback<IconicShapeMorph>,
        TwoWayPlayback<IconicShapeMorph> {
  /// The morph on screen and the spec it was made with. New ones wait for their
  /// icons.
  ShapeMorphGeometry? _geometry;
  late ShapeMorphSpec _spec = widget.spec;

  @override
  List<String> iconsOf(IconicShapeMorph widget) => <String>[
    widget.from,
    widget.to,
  ];
  @override
  IconicAnimatedIconController? remoteOf(IconicShapeMorph widget) =>
      widget.controller;
  @override
  bool autoplayOf(IconicShapeMorph widget) => widget.autoplay;
  @override
  VoidCallback? get onEnd => widget.onEnd;
  @override
  Duration get clockDuration => widget.duration;
  @override
  bool isBackwards(IconicShapeMorph widget) => widget.reverse;
  @override
  bool get isToggle => widget._isToggle;
  @override
  double? scrubOf(IconicShapeMorph widget) => widget.scrub;

  @override
  bool take(List<IconGeometry>? icons) {
    _spec = widget.spec;
    _geometry =
        icons == null
            ? null
            : ShapeMorphGeometry.build(icons[0], icons[1], _spec);
    return _geometry != null;
  }

  @override
  void changed(IconicShapeMorph old) {
    if (old.spec != widget.spec) retake();
    super.changed(old);
  }

  @override
  Widget build(BuildContext context) {
    final geometry = _geometry;
    final color = widget.color ?? ambientInk(context);
    if (geometry == null) {
      return ListenableBuilder(
        listenable: clock,
        builder:
            (context, _) => IconStandIn(
              isFar ? widget.to : widget.from,
              size: widget.size,
              color: isFar ? widget.colorEnd ?? color : color,
              strokeWidth: widget.strokeWidth,
              semanticLabel: widget.semanticLabel,
            ),
      );
    }
    final scrub = widget.scrub;
    return iconCanvas(
      context,
      size: widget.size,
      label: widget.semanticLabel,
      painter: ShapeMorphPainter(
        geometry: geometry,
        animation:
            scrub == null ? clock : AlwaysStoppedAnimation<double>(scrub),
        color: color,
        colorEnd: widget.colorEnd,
        chromeColor: widget.chromeColor,
        chromeColorEnd: widget.chromeColorEnd,
        spec: _spec,
        strokeWidth: widget.strokeWidth,
        reverse: mirrored,
      ),
    );
  }
}
