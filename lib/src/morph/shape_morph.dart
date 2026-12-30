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
import 'likeness.dart';
import 'morph_cache.dart';
import 'shape_blend.dart';
import 'shape_copy.dart';
import 'shape_figure.dart';
import 'shape_ink.dart';
import 'shape_shift.dart';
import 'shape_turn.dart';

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
  /// Like is matched with like, so that parts travel as little as possible. An icon
  /// that is the other one after a quarter turn, as an arrow is that points another way,
  /// turns. One that is in the other as a whole, as a heart is in a heart with a circle
  /// around it, only changes its size.
  ///
  /// What has most of its ink in the same place in both icons does not travel at all.
  /// An outline fills in, or empties, where it is. One that is only interrupted in the
  /// other icon, to let a slash through, opens a gap. And where one solid is mostly
  /// another, but for a piece cut out of it or a detail more, that fades, while the rest
  /// slides over if it is a little to the side. Either could still bend into the other,
  /// and will if that makes less of a mess.
  final bool autoPair;

  /// How many points [ShapeMorphPair.from] and [ShapeMorphPair.to] report. The
  /// morph itself blends curves and does not sample.
  final int samples;

  /// How far apart two parts may lie, in viewBox units, and still count as the
  /// same part, which then holds still, or eases over that distance. It is too
  /// little to mistake one feature for another.
  ///
  /// What a slash leaves of an outline may be up to six times as far from it, though no
  /// further than a unit and a half. Some sets draw it a little smaller.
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
    this._samples, {
    List<LineBlend> lines = const <LineBlend>[],
    List<LineBlend> closing = const <LineBlend>[],
    List<LineBlend> opening = const <LineBlend>[],
    List<LineBlend> holes = const <LineBlend>[],
    PathFillType rule = PathFillType.nonZero,
    bool swells = false,
    _Change change = _Change.bends,
    bool isEdge = false,
    Offset shift = Offset.zero,
    (IconTurn, ShapeMorphPair)? turned,
  }) : _lines = lines,
       _closing = closing,
       _opening = opening,
       _holes = holes,
       _rule = rule,
       _swells = swells,
       _change = change,
       _isEdge = isEdge,
       _shift = shift,
       _turned = turned;

  factory ShapeMorphPair._between(IconPiece a, IconPiece b, int samples) {
    if (!a.ink.fill && !b.ink.fill) {
      return ShapeMorphPair._(
        a,
        b,
        samples,
        lines: <LineBlend>[LineBlend.between(a.outline.curve, b.outline.curve)],
      );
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
      final partner = PieceMatcher.assign(<Float64List>[
        for (final c in here)
          Float64List.fromList(<double>[
            for (final d in there)
              (from.carry(c.centroid, to) - d.centroid).distance +
                  PieceMatcher.unlike(c.length, d.length),
          ]),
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
      lines: lines,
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

  /// Whether one is a line and the other the solid it is the edge of.
  final bool _isEdge;

  /// How far the two are apart, if they are the same but for that and a detail.
  final Offset _shift;

  /// The turn that makes one of the other, if there is one, and what little else there
  /// is to it: from [source] as it is once it has turned to [target].
  final (IconTurn, ShapeMorphPair)? _turned;

  /// Whether a single straight line becomes a solid, or the other way round.
  late final bool _isBar = () {
    if (source.ink.fill == target.ink.fill) return false;
    final line = (source.ink.fill ? target : source).outline;
    return !line.isClosed && line.curve.segments == 1;
  }();

  /// How the line is drawn on the way from the one to the other.
  late final (Ink, Ink) _inks =
      _isBar
          ? (source.ink.forBar, target.ink.forBar)
          : inksBetween(source, target);

  late final LineBlend _outline =
      _lines.isEmpty
          ? LineBlend.between(source.outline.curve, target.outline.curve)
          : _lines.first;

  /// How the inside is told from the outside on the way.
  final PathFillType _rule;
  final int _samples;

  /// Points along the outline of [source], each the partner of the one at the
  /// same place in [to].
  late final List<Offset> from = switch (_turned) {
    (final turn, final rest) => rest.from.map(turn.before).toList(),
    null => LineBlend.pointsOf(_outline, _samples, end: false),
  };

  /// Points along the outline of [target].
  late final List<Offset> to =
      _turned?.$2.to ?? LineBlend.pointsOf(_outline, _samples, end: true);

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
    final opacity = a.opacity + (b.opacity - a.opacity) * u;
    if (opacity < 1 && (a.fill || b.fill) && (a.stroke || b.stroke)) {
      // The half of the line that is on the shape would show.
      return drawPartAsOne(
        canvas,
        roomFor(IconGeometry.grid),
        pen,
        opacity,
        () => _draw(canvas, pen, move, 1),
      );
    }
    _draw(canvas, pen, move, opacity);
  }

  /// Paints it on the way, in ink that is as strong as [opacity] says.
  void _draw(Canvas canvas, Paint pen, double move, double opacity) {
    final a = source.ink, b = target.ink;
    final u = move.clamp(0.0, 1.0);

    // A fill floods in or drains out as an outline becomes a solid, while the
    // stroke it no longer needs thins away.
    final solid =
        opacity *
        switch ((a.fill, b.fill)) {
          (false, false) => 0,
          (true, false) when !_swells => _flooded(1 - u),
          (false, true) when !_swells => _flooded(u),
          _ => 1,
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
        _inks.$1,
        _inks.$2,
        u,
        (path) {
          for (final line in lines) {
            line.appendAt(path, move);
          }
        },
        alpha: opacity,
        width: pen.strokeWidth * weight,
      );
    }

    stroke(_lines, before + (after - before) * u);
    // Drawn at full weight, what is still no more than a point would be a dot.
    stroke(_closing, before * (1 - u));
    stroke(_opening, after * u);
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
    final all = _lines.followedBy(_closing).followedBy(_opening);
    final solid =
        _holes.isEmpty
            ? within(all)
            : _holes
                .map((hole) => within(<LineBlend>[hole]))
                .fold(within(_lines.take(1)), (ink, hole) => ink - hole);
    final width =
        ((a.stroke ? pens.$1 * a.weight : 0) +
            (b.stroke ? pens.$2 * b.weight : 0)) /
        2;
    return width == 0
        ? solid
        : solid |
            InkMap.along(
              all.map((line) => (line.halfWay, true)),
              width,
              StrokeCap.butt,
            );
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

/// Parts of one icon, in as few drawings as show them the way they are in it. Lines of
/// one ink are one, or the soft edges of two would show where they meet, and so are the
/// figures of one shape.
final class _Drawings {
  factory _Drawings(Iterable<IconPiece> parts, double pen) {
    final together = <Object, List<IconPiece>>{};
    for (final part in parts) {
      final whole = part.ink.fill ? part.shape : part.ink;
      (together[whole] ??= <IconPiece>[]).add(part);
    }
    return _Drawings._(together.values.toList(), pen);
  }

  _Drawings._(this._parts, this._pen);

  final List<List<IconPiece>> _parts;

  /// How wide the lines of the icon are.
  final double _pen;

  late final List<(Ink, Path)> all = <(Ink, Path)>[
    for (final parts in _parts)
      (
        parts.first.ink,
        parts.fold(
          Path()..fillType = parts.first.ink.fillType,
          (path, part) => path..addPath(part.path, Offset.zero),
        ),
      ),
  ];

  /// Whether some of them lie over each other, which would show if they were faint.
  late final bool _overlap = () {
    if (_parts.length < 2) return false;
    final inks = <InkMap>[
      for (final parts in _parts) InkMap.ofAll(parts, _pen),
    ];
    final whole = inks.reduce((a, b) => a | b);
    return inks.fold(-whole.area, (sum, ink) => sum + ink.area) > 0.5;
  }();

  /// Paints them all on [room] with [pen], as strong as [alpha] says and no fainter
  /// for their own opacity.
  void paint(Canvas canvas, Rect room, Paint pen, double alpha) {
    void draw(double alpha) {
      for (final (ink, path) in all) {
        ink.paint(canvas, path, pen, alpha: alpha / ink.opacity);
      }
    }

    alpha < 1 && _overlap
        ? drawPartAsOne(canvas, room, pen, alpha, () => draw(1))
        : draw(alpha);
  }
}

/// The parts that turn into others as they are, where they are or on their way over.
final class _Dissolve {
  factory _Dissolve(List<ShapeMorphPair> pairs, (double, double) pens) {
    bool isEdge(IconPiece part) =>
        !part.ink.fill &&
        pairs
            .where(
              (p) => identical(p.source, part) || identical(p.target, part),
            )
            .every((pair) => pair._isEdge);
    final goes = pairs.map((pair) => pair.source).toSet();
    final comes = pairs.map((pair) => pair.target).toSet();
    _Drawings drawn(Set<IconPiece> parts, double pen, {required bool edges}) =>
        _Drawings(parts.where((part) => isEdge(part) == edges), pen);
    return _Dissolve._(
      pairs.first,
      drawn(goes, pens.$1, edges: false),
      drawn(comes, pens.$2, edges: false),
      drawn(goes, pens.$1, edges: true),
      drawn(comes, pens.$2, edges: true),
    );
  }

  _Dissolve._(
    ShapeMorphPair pair,
    this._goes,
    this._comes,
    this._thins,
    this._swells,
  ) : change = pair._change,
      shift = pair._shift,
      opacity = pair.source.opacity;

  /// What there is of each kind among [pairs], of icons whose lines are [pens] wide.
  static List<_Dissolve> among(
    List<ShapeMorphPair> pairs,
    (double, double) pens,
  ) {
    final kinds = <(_Change, Offset, double), List<ShapeMorphPair>>{};
    for (final pair in pairs) {
      if (pair._change == _Change.bends) continue;
      final kind = (pair._change, pair._shift, pair.source.opacity);
      (kinds[kind] ??= <ShapeMorphPair>[]).add(pair);
    }
    return <_Dissolve>[for (final kind in kinds.values) _Dissolve(kind, pens)];
  }

  final _Change change;

  /// How far what comes is from what goes. They slide over together.
  final Offset shift;

  /// How strong all of it is.
  final double opacity;
  final _Drawings _goes, _comes;

  /// The lines that are the edge of a solid. They thin away as it comes up, or are
  /// there before it has gone.
  final _Drawings _thins, _swells;

  late final Iterable<(Ink, Path)> _all = _goes.all
      .followedBy(_comes.all)
      .followedBy(_thins.all)
      .followedBy(_swells.all);

  /// What all of it takes up on the canvas, but for the width of the lines.
  late final Rect _box = _all
      .map((drawing) => drawing.$2.getBounds())
      .reduce((a, b) => a.expandToInclude(b))
      .inflate(shift.distance);

  /// The heaviest line in it, to that of the icon.
  late final double _heaviest = _all
      .map((drawing) => drawing.$1.stroke ? drawing.$1.weight : 0.0)
      .reduce(math.max);

  void paint(Canvas canvas, Paint pen, double move) {
    // However sharp its corners, a line reaches no further than twice its width.
    final room = _box.inflate(1 + 2 * _heaviest * pen.strokeWidth);
    if (opacity == 1) return _draw(canvas, room, pen, move);
    drawPartAsOne(
      canvas,
      room,
      pen,
      opacity,
      () => _draw(canvas, room, pen, move),
    );
  }

  void _draw(Canvas canvas, Rect room, Paint pen, double move) {
    final there = switch (change) {
      _Change.fillsIn => ShapeMorphPair._flooded(move),
      _Change.empties => 1 - ShapeMorphPair._flooded(1 - move),
      _ => move,
    };
    void draw(_Drawings parts, double alpha, Offset by) =>
        by == Offset.zero
            ? parts.paint(canvas, room, pen, alpha)
            : drawElsewhere(
              canvas,
              pen,
              () => canvas.translate(by.dx, by.dy),
              () => parts.paint(canvas, room, pen, alpha),
            );
    void goes() => draw(_goes, 1 - there, shift * move);
    void comes() => draw(_comes, there, shift * (move - 1));
    if (there <= 0) {
      goes();
    } else if (there >= 1) {
      comes();
    } else {
      dissolve(canvas, room, pen, comes: comes, goes: goes);
    }
    void edge(_Drawings lines, double weight) {
      for (final (ink, path) in lines.all) {
        ink.line(
          canvas,
          pen,
          (line) => line.addPath(path, Offset.zero),
          weight: weight,
        );
      }
    }

    edge(_thins, 1 - move);
    edge(_swells, move);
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

/// What two icons have in common, which stays where it is while the one becomes the
/// other. Not exported.
final class CommonGround {
  CommonGround._(this.still, this._shifts, this.gaps, this.goes, this.comes);

  /// That of [from] and [to], leaving out the pieces in [but].
  factory CommonGround.of(
    IconGeometry from,
    IconGeometry to, {
    List<IconPiece> but = const <IconPiece>[],
  }) {
    final planner = _Planner(from, to, const ShapeMorphSpec());
    but.forEach(planner.sources.remove);
    but.forEach(planner.targets.remove);
    planner._findStill();
    if (!planner._isCrowd) planner._findRemains();
    return planner.common;
  }

  /// The parts both have, as the second draws them.
  final List<IconPiece> still;

  /// Those of which one has only a stretch or two.
  final List<ShapeMorphGap> gaps;

  /// How each of [still] eases over to that, or null where the two are the same to
  /// the last digit that shows.
  final List<ShapeMorphPair?> _shifts;

  /// What is left of the first icon, and of the second.
  final List<IconPiece> goes, comes;

  /// Paints it all with [pen] at the moment [t], when what moves is [move] of the
  /// way.
  void paint(Canvas canvas, Paint pen, double t, double move) {
    for (var i = 0; i < still.length; i++) {
      final shift = _shifts[i];
      shift == null
          ? still[i].paint(canvas, pen)
          : shift._paint(canvas, pen, t, move);
    }
    for (final gap in gaps) {
      gap._paint(canvas, pen, t, move);
    }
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

  /// Every part of the one is weighed up against every part of the other. Hardly any
  /// icon has so many left that this would take long, and if one does, any will do.
  bool get _isCrowd => sources.length * targets.length > PieceMatcher.crowd;

  /// The same for telling whether they are alike, which takes next to nothing for each.
  static const int _multitude = 100000;

  CommonGround get common =>
      CommonGround._(_still, _shifts, _gaps, sources, targets);

  ShapeMorphGeometry plan() {
    _findStill();
    for (final (a, b) in spec.pairs) {
      if (sources.isEmpty || targets.isEmpty) break;
      _pair(_nearest(sources, a), _nearest(targets, b));
    }
    if (spec.autoPair && _isCrowd) {
      while (sources.isNotEmpty && targets.isNotEmpty) {
        _pair(sources.first, targets.first);
      }
    } else if (spec.autoPair) {
      _findTurn();
      // Three parts are no coincidence. With fewer there may be something better.
      _findCopy(3);
      _findRemains();
      // Of an outline that is divided up, each compartment may be a solid in the other
      // icon. That has less in common with it than all of them together. But where this
      // takes in so much that the whole is not alike, a part of it may be.
      _findKin(0.3);
      _findKin(0.7);
      _findKinApart();
      // Better a line that is not all accounted for than none.
      _findGaps(spec.stillTolerance, 1 / 8, inFull: false);
      _findCopy(1);
      _findKin(0.3, isLast: true);
      final a = List<IconPiece>.of(sources), b = List<IconPiece>.of(targets);
      for (final (i, j) in PieceMatcher(a, b).match()) {
        _pair(a[i], b[j]);
      }
    }
    return ShapeMorphGeometry._(common, pairs: _pairs, from: from, to: to);
  }

  /// Finds what is left of one icon in the other after a quarter turn, if that is all
  /// there is to it. Some sets draw an arrow anew for every way that it may point, a
  /// little longer or not as sharp.
  void _findTurn() {
    final near = math.min(4 * spec.stillTolerance, 1.0);
    final turn = IconTurn.find(sources, targets, near);
    if (turn == null) return;
    for (final (part, turned, target) in turn.parts) {
      _take(
        ShapeMorphPair._(
          part,
          target,
          spec.samples,
          turned: (turn, _bend(turned, target)),
        ),
      );
    }
  }

  /// Finds what is left of one icon in the other as a whole, if it is there at another
  /// size or in another place, and that is [least] parts or more.
  void _findCopy(int least) {
    final found = IconCopy.find(sources, targets);
    if (found.length < least) return;
    for (final (a, b) in found) {
      _pair(a, b);
    }
  }

  /// Finds the lines that one icon has only a stretch or two of.
  ///
  /// That may be anything that lies on the line, but for a dash, which may well have
  /// nothing to do with it. Some sets draw it a little smaller than the whole. Then it
  /// takes more of it to tell, and a gap that is wider than it is off. Without one it
  /// is only the same line at another size, and may as well bend.
  void _findRemains() {
    final near = spec.stillTolerance;
    _findGaps(near, 1 / 8);
    final far = math.min(6 * near, 1.5);
    if (far > near) _findGaps(far, 1 / 2, gap: far);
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

  /// Finds what is the same in both, and after that what is nearly so.
  void _findStill() {
    for (final least in const <Likeness>[Likeness.same, Likeness.near]) {
      sources.removeWhere((a) {
        if (sources.length * targets.length > _multitude) return false;
        final at = targets.indexWhere(
          (b) => Likeness.of(a, b, spec.stillTolerance).index >= least.index,
        );
        if (at < 0) return false;
        final b = targets.removeAt(at);
        _still.add(b);
        _shifts.add(least == Likeness.same ? null : _bend(a, b));
        return true;
      });
    }
  }

  /// Finds the lines of one icon that the other has the remains of. These come to the
  /// share [least] of the line, lie within [tolerance] of it, and leave a [gap] of so
  /// much between them.
  void _findGaps(
    double tolerance,
    double least, {
    double gap = 0,
    bool inFull = true,
  }) {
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
            if (areInkedAlike(part.ink, whole.ink, ends: ends) &&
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
        if (line.widest < gap) return false;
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
  ///
  /// If this [isLast], for there is nothing better to be found, a tile comes up behind
  /// the sign that is then cut out of it, rather than grow out of a part of that.
  void _findKin(double least, {bool isLast = false}) {
    for (final kin in Kin.among(
      sources,
      targets,
      _pens,
      least: least,
      belong: _belong,
    )) {
      // A single line bends into whatever solid it lies on, and fills in as it does.
      if (!kin.isClose && (!isLast || kin.isMixed && kin.isPair)) continue;
      if (!_canBend(kin)) {
        _dissolve(kin);
      } else if (kin.isClose) {
        _matchUp(kin.goes, kin.comes).forEach(_take);
      }
    }
  }

  /// The same for solids that are a little to the side of what they are in the other
  /// icon.
  void _findKinApart() {
    bool isSolid(IconPiece part) => part.ink.fill;
    var isMore = true;
    while (isMore) {
      final there = targets.where(isSolid).toList();
      final shift = IconShift.find(
        sources.where(isSolid).toList(),
        there,
        _pens,
      );
      if (shift == null) return;
      final found = Kin.among(
        shift.parts,
        there,
        _pens,
        least: 0.7,
        belong: const <(IconPiece, IconPiece)>{},
      );
      isMore = false;
      for (final kin in found) {
        if (!kin.isClose) continue;
        isMore = true;
        if (!_canBend(kin)) {
          _dissolve(kin, shift);
          continue;
        }
        for (final pair in _matchUp(kin.goes, kin.comes)) {
          _pair(shift.originOf(pair.source), pair.target);
        }
      }
    }
  }

  /// Which of [goes] would best bend into which of [comes].
  List<ShapeMorphPair> _matchUp(List<IconPiece> goes, List<IconPiece> comes) =>
      <ShapeMorphPair>[
        for (final (i, j) in PieceMatcher(goes, comes).match())
          _bend(goes[i], comes[j]),
      ];

  /// Whether [kin] can bend into each other without making a mess.
  bool _canBend(Kin kin) {
    if (kin.isMixed) return false;
    InkMap half(
      List<IconPiece> goes,
      List<IconPiece> comes,
      (double, double) pens,
    ) => _matchUp(
      goes,
      comes,
    ).map((pair) => pair._halfWay(pens)).reduce((a, b) => a | b);
    // The way back is not always the same way, and what is a mess on the one is none to
    // be seen on the other.
    return !kin.isMessy(half(kin.goes, kin.comes, _pens)) &&
        !kin.isMessy(half(kin.comes, kin.goes, (_pens.$2, _pens.$1)));
  }

  /// Has one of [kin] turn into the other, where it is or as both go the way of [shift].
  void _dissolve(Kin kin, [IconShift? shift]) {
    final change =
        kin.fillsIn
            ? _Change.fillsIn
            : kin.empties
            ? _Change.empties
            : _Change.dissolves;
    for (final (a, b) in kin.couples) {
      _take(
        ShapeMorphPair._(
          shift?.originOf(a) ?? a,
          b,
          spec.samples,
          change: change,
          isEdge: a.ink.fill != b.ink.fill && kin.isEdge(a.ink.fill ? b : a),
          shift: shift?.by ?? Offset.zero,
        ),
      );
    }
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

/// A shape morph worked out: what holds still, what becomes what, what leaves
/// and what arrives. That happens once for a pair of icons and a spec, however
/// many widgets show them. A [ShapeMorphPainter] paints it.
@immutable
class ShapeMorphGeometry {
  ShapeMorphGeometry._(
    this._common, {
    required this.pairs,
    required this.from,
    required this.to,
  });

  final CommonGround _common;

  /// The parts both icons have, as the second draws them. They hold still, but
  /// for one that the first draws a hair differently: that eases over.
  List<IconPiece> get still => _common.still;

  /// The parts that hold still too, but for a stretch that opens or closes.
  List<ShapeMorphGap> get gaps => _common.gaps;

  /// The parts that become each other. One may be in several pairs, if it takes the
  /// place of several: a solid that of the lines it is drawn over, say.
  final List<ShapeMorphPair> pairs;

  /// The parts only the first icon has.
  List<IconPiece> get exits => _common.goes;

  /// The parts only the second icon has.
  List<IconPiece> get enters => _common.comes;

  /// The first icon.
  final IconGeometry from;

  /// The second icon.
  final IconGeometry to;

  /// Those of [pairs] that turn, those that dissolve into each other, and those that
  /// bend.
  late final List<(IconTurn, ShapeMorphPair)> _turning =
      <(IconTurn, ShapeMorphPair)>[
        for (final pair in pairs)
          if (pair._turned case final turned?) turned,
      ];
  late final List<_Dissolve> _dissolves = _Dissolve.among(pairs, (
    from.strokeWidth,
    to.strokeWidth,
  ));
  late final List<ShapeMorphPair> _moving = <ShapeMorphPair>[
    for (final pair in pairs)
      if (pair._change == _Change.bends && pair._turned == null) pair,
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
      geometry._common.paint(canvas, _pen, t, move);
    }
    if (!moving) return;

    tint(color, colorEnd, colors);
    final turning = geometry._turning;
    if (turning.isNotEmpty) {
      drawElsewhere(canvas, _pen, () => turning.first.$1.lay(canvas, move), () {
        for (final (_, rest) in turning) {
          rest._paint(canvas, _pen, t, move);
        }
      });
    }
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
/// outline fills in or empties where it is, an arrow that points another way turns,
/// and each remaining part bends into its counterpart.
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
