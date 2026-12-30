/// @docImport 'icon_morph.dart';
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../icon_contour.dart';
import '../icon_geometry.dart';
import '../ink.dart';
import '../polybezier.dart';
import 'flight.dart';
import 'likeness.dart';
import 'morph_cache.dart';
import 'morph_plan.dart';
import 'path_morph.dart';
import 'shape_blend.dart';
import 'shape_morph.dart';

/// Everything about a worm morph that does not change from frame to frame: the
/// route the travelling line takes, the pieces that leave and arrive around it,
/// and those that stay.
///
/// Worked out once for a pair of icons and a plan, however many widgets show
/// them. A frame then costs one cut out of that route and nothing else.
@immutable
class MorphGeometry {
  MorphGeometry._(this._trip, this._common, this.from, this.to);

  final _Trip _trip;
  final CommonGround _common;

  /// Whether a line travels at all. None has to where one icon is the other with
  /// something added to it, or taken away.
  bool get travels => _trip.flight != null;

  /// Arc length at which the source line ends and the flight begins.
  double get lSrc => _trip.leaves;

  /// Arc length at which the flight lands and the target line begins.
  double get sEntry => _trip.lands;

  /// Arc length of the whole route.
  double get lTot => _trip.route.length;

  /// The piece of the source icon that travels, or if none does, the longest of
  /// those that stay.
  IconPiece get sourceHero => _trip.source;

  /// The piece of the target icon it becomes.
  IconPiece get targetHero => _trip.target;

  /// The pieces both icons have, as the target draws them. They stay where they
  /// are.
  List<IconPiece> get still => _common.still;

  /// The lines that stay as well, but of which one of the icons has only a stretch
  /// or two.
  List<ShapeMorphGap> get gaps => _common.gaps;

  /// The rest of the source icon, which leaves as [IconMorphPlan.exit] says.
  late final List<IconPiece> srcRest = _without(_common.goes, _trip.source);

  /// The rest of the target icon, which arrives as [IconMorphPlan.assemble]
  /// says.
  late final List<IconPiece> flips = _without(_common.comes, _trip.target);

  /// The icon the morph starts from.
  final IconGeometry from;

  /// The icon it ends on.
  final IconGeometry to;

  /// Edge of the square box the morph is laid out on.
  double get viewBox => to.viewBox;

  /// The point [distance] along the route.
  Offset pointAt(double distance) => _trip.route.pointAt(distance);

  /// The direction of travel [distance] along the route.
  Offset tangentAt(double distance) => _trip.route.tangentAt(distance);

  static final MorphCache<IconMorphPlan, MorphGeometry> _made =
      MorphCache<IconMorphPlan, MorphGeometry>();

  /// Works out the morph from [from] to [to] under [plan], or finds it if that
  /// has been done.
  static MorphGeometry build(
    IconGeometry from,
    IconGeometry to,
    IconMorphPlan plan,
  ) => _made.find(from, to, plan, () => _build(from, to, plan));

  static MorphGeometry _build(
    IconGeometry from,
    IconGeometry to,
    IconMorphPlan plan,
  ) {
    if (from.pieces.isEmpty || to.pieces.isEmpty) {
      throw ArgumentError(
        'IconicMorph needs something to draw at both ends, and '
        '${from.pieces.isEmpty ? 'the source' : 'the target'} icon has no '
        'visible shapes. Check its path data.',
      );
    }
    if (plan.choosesHeroes) {
      final common = CommonGround.of(from, to);
      return MorphGeometry._(_bestTrip(common, plan), common, from, to);
    }
    final source = from.pieces[plan.resolveSource(_outlines(from))];
    final target = to.pieces[plan.resolveHeroTarget(_outlines(to))];
    // A line that is named travels, unless it is there already.
    if (Likeness.of(source, target, rounding) == Likeness.same) {
      final common = CommonGround.of(from, to);
      return MorphGeometry._(_Trip.none(source, target), common, from, to);
    }
    final common = CommonGround.of(from, to, but: <IconPiece>[source, target]);
    final trip = _plannedTrip(source, target, common, plan);
    return MorphGeometry._(trip, common, from, to);
  }

  /// The trip a plan spells out.
  ///
  /// An open line launches from its right-hand end and is landed on at its
  /// left, unless the plan flips it. That is a convention, and for a nearly
  /// vertical line an arbitrary one, which is what the plan's flips are for.
  ///
  /// A ring has no ends at all, only wherever its author happened to start
  /// drawing. So it is opened at the point, and run in the direction, that
  /// gives the flight the most natural way across. Flipping it sends the line
  /// round the other way.
  static _Trip _plannedTrip(
    IconPiece source,
    IconPiece target,
    CommonGround common,
    IconMorphPlan plan,
  ) {
    final from = source.outline.curve, to = target.outline.curve;
    var out = Gate.of(from, launching: true, flip: plan.flipSource);
    var into = Gate.of(to, launching: false, flip: plan.flipTarget);
    _Trip fly() => _fly(_across(source, target, out, into), common, plan);
    final trip = fly();
    final flipsSource = plan.flipSource && from.isClosed;
    final flipsTarget = plan.flipTarget && to.isClosed;
    if (!flipsSource && !flipsTarget) return trip;
    List<Gate> otherWay(List<Gate> gates, Gate? taken) =>
        gates.where((g) => g.reversed != taken?.reversed).toList();
    if (flipsSource) out = otherWay(out, trip.out);
    if (flipsTarget) into = otherWay(into, trip.into);
    return fly();
  }

  /// The trip that looks best when the plan leaves it open: between two lines
  /// worth watching, by a flight with room to be graceful.
  static _Trip _bestTrip(CommonGround common, IconMorphPlan plan) {
    if (common.goes.isEmpty || common.comes.isEmpty) {
      return <_Trip>[
        for (final piece in common.still) _Trip.none(piece, piece),
        for (final gap in common.gaps)
          gap.opens
              ? _Trip.none(gap.whole, gap.parts.first)
              : _Trip.none(gap.parts.first, gap.whole),
      ].reduce((a, b) => b.route.length > a.route.length ? b : a);
    }

    // Long lines make the best travellers. Setting off from low in the icon is
    // the signature, so it counts for something too.
    double leaving(IconPiece p) =>
        0.3 * (p.centroid - IconMorphPlan.kSourceAnchor).distance -
        0.35 * math.min(p.outline.length, 24);
    double joining(IconPiece p) => -0.45 * math.min(p.outline.length, 24);
    List<(IconPiece, double, List<Gate>)> shortlist(
      List<IconPiece> pieces,
      double Function(IconPiece) by, {
      required bool launching,
    }) {
      final costs = <double>[for (final piece in pieces) by(piece)];
      final order = List<int>.generate(pieces.length, (i) => i)..sort((a, b) {
        final d = costs[a].compareTo(costs[b]);
        return d != 0 ? d : a.compareTo(b);
      });
      // A dot has nothing to travel with, so only an icon of dots offers one.
      final lines = order.where((i) => pieces[i].outline.length > 2);
      return <(IconPiece, double, List<Gate>)>[
        for (final i in (lines.isEmpty ? order : lines).take(4))
          (
            pieces[i],
            costs[i],
            Gate.of(pieces[i].outline.curve, launching: launching, any: true),
          ),
      ];
    }

    final targets = shortlist(common.comes, joining, launching: false);
    return _fly(
      <_Way>[
        for (final (source, left, out) in shortlist(
          common.goes,
          leaving,
          launching: true,
        ))
          for (final (target, joined, into) in targets)
            ..._across(source, target, out, into, left + joined),
      ],
      common,
      plan,
    );
  }

  /// The most promising ways from [source] by one of [out] to [target] by one of
  /// [into]. What is to be said for the two pieces makes them [cost] less.
  static Iterable<_Way> _across(
    IconPiece source,
    IconPiece target,
    List<Gate> out,
    List<Gate> into, [
    double cost = 0,
  ]) {
    final ways = <_Way>[];
    for (final a in out) {
      // The two best ways in, which of an open line are both of its ends.
      var first = double.infinity, second = double.infinity;
      Gate? best, next;
      for (final b in into) {
        final guess = a.costTo(b);
        if (best == null || guess < first) {
          (second, next) = (first, best);
          (first, best) = (guess, b);
        } else if (next == null || guess < second) {
          (second, next) = (guess, b);
        }
      }
      for (final (b, guess) in <(Gate?, double)>[
        (best, first),
        (next, second),
      ]) {
        if (b == null) continue;
        // Between two that are as good, the line keeps to its habits.
        final habit = (a.isUsual ? 0.0 : 0.5) + (b.isUsual ? 0.0 : 0.5);
        ways.add((
          source: source,
          target: target,
          out: a,
          into: b,
          cost: cost + habit,
          guess: cost + habit + guess,
        ));
      }
    }
    ways.sort((a, b) => a.guess.compareTo(b.guess));
    return ways.take(6);
  }

  /// The best of [ways]. They are flown to see, the most promising first, until none
  /// that is left could be better.
  static _Trip _fly(
    Iterable<_Way> ways,
    CommonGround common,
    IconMorphPlan plan,
  ) {
    final order = ways.toList()..sort((a, b) => a.guess.compareTo(b.guess));
    _Trip? best;
    var least = double.infinity;
    for (final way in order.take(12)) {
      if (best != null && way.guess >= least) break;
      final flight = Flight.between(
        way.out.point,
        way.out.heading,
        way.into.point,
        way.into.heading,
        plan,
        room: _room(way.source, way.target, common),
        most: least - way.cost,
      );
      var cost = way.cost + flight.cost;
      if (best != null && cost >= least) continue;
      if (_Trip.isKnotted(way.out, way.into, flight)) cost += 20;
      if (best != null && cost >= least) continue;
      least = cost;
      best = _Trip(way.source, way.target, way.out, way.into, flight);
    }
    return best!;
  }

  /// Where there is room to fly from [source] to [target]: anywhere in the icon, or
  /// if they are both inside a frame that stays, like a circle round them, in there.
  static Rect _room(IconPiece source, IconPiece target, CommonGround common) {
    final lines = source.bounds.expandToInclude(target.bounds);
    var room = Flight.everywhere;
    for (final piece in common.still) {
      for (final frame in piece.contours) {
        if (!frame.isClosed) continue;
        // Half a stroke, and as much again if the frame itself is a line.
        final inside = frame.bounds.deflate(piece.ink.stroke ? 2 : 1);
        if (inside.width < room.width &&
            inside.left <= lines.left &&
            inside.top <= lines.top &&
            inside.right >= lines.right &&
            inside.bottom >= lines.bottom) {
          room = inside;
        }
      }
    }
    return room;
  }

  static List<IconContour> _outlines(IconGeometry g) => <IconContour>[
    for (final p in g.pieces) p.outline,
  ];

  static List<IconPiece> _without(List<IconPiece> pieces, IconPiece hero) =>
      <IconPiece>[
        for (final piece in pieces)
          if (!identical(piece, hero)) piece,
      ];

  /// The two lines the morph travels between, each running the way it does:
  /// the source toward the end the head launches from, the target from the end
  /// it lands on.
  static ({List<Offset> src, List<Offset> dst}) resolveHeroLines(
    IconGeometry from,
    IconGeometry to,
    IconMorphPlan plan,
  ) {
    final trip = build(from, to, plan)._trip;
    List<Offset> points(Polybezier c) =>
        PathMorph.resampleContour(contourAlong(c), plan.samples);
    return (src: points(trip.sourceLine), dst: points(trip.targetLine));
  }

  /// The route between two oriented ends, as [steps] points and both ends: a
  /// smooth curve that leaves [from] along [fromTan] and arrives at [to] along
  /// [toTan].
  ///
  /// It leaves and arrives with no curvature, so there is never a hook at
  /// either end. [launch] and [land] are how long each of those stretches
  /// breathes, as a share of the gap. Two ends facing opposite ways would force
  /// a hard reversal in the middle; [bow] swings the whole path out to one side
  /// instead, by that share of the gap, its sign choosing the side and [bias]
  /// where it peaks. [runway] adds a dead straight stretch at each end first.
  static List<Offset> flightCurve(
    Offset from,
    Offset fromTan,
    Offset to,
    Offset toTan, {
    double launch = 0.5,
    double land = 0.5,
    double bow = 0.0,
    double bias = 0.5,
    double runway = 0.0,
    int steps = 64,
  }) {
    if ((to - from).distance < 1e-6) return <Offset>[from, to];
    final flight = Flight.shares(
      from,
      unit(fromTan),
      to,
      unit(toTan),
      launch: launch,
      land: land,
      bow: bow,
      bias: bias,
      runway: runway,
    );
    return <Offset>[
      from,
      for (var i = 0; i <= steps; i++) flight.at(i / steps),
      to,
    ];
  }

  /// [v] scaled to unit length, or straight up for a zero vector.
  static Offset unit(Offset v) {
    final d = v.distance;
    return d < 1e-6 ? const Offset(0, -1) : v / d;
  }

  /// Smoothstep: 0 to 1 over 0..1, flat at both ends.
  static double smooth01(double x) {
    final u = x.clamp(0.0, 1.0);
    return u * u * (3 - 2 * u);
  }
}

/// The workings of a morph, for its painter. Not exported.
extension MorphGeometryInternals on MorphGeometry {
  /// The travelling line's whole path.
  Polybezier get route => _trip.route;

  /// How it is inked at either end.
  (Ink, Ink) get inks => _trip.inks;

  /// Paints what stays where it is, at the moment [t], when what moves is [move] of
  /// the way.
  void paintStill(Canvas canvas, Paint pen, double t, double move) =>
      _common.paint(canvas, pen, t, move);
}

/// A way from one piece to another: by which gates, what is to be said against it
/// already, and a guess at what it costs with the flight.
typedef _Way =
    ({
      IconPiece source,
      IconPiece target,
      Gate out,
      Gate into,
      double cost,
      double guess,
    });

/// Which lines travel, opened at their gates and turned the way they do, and the
/// flight that joins them.
final class _Trip {
  _Trip(
    this.source,
    this.target,
    Gate this.out,
    Gate this.into,
    Flight this.flight,
  );

  /// The line of [source] is that of [target], or of what is left of it.
  _Trip.none(this.source, this.target) : out = null, into = null, flight = null;

  final IconPiece source, target;
  final Gate? out, into;
  final Flight? flight;

  late final Polybezier sourceLine = out?.line ?? source.outline.curve;
  late final Polybezier targetLine = into?.line ?? target.outline.curve;
  late final Polybezier route =
      flight == null
          ? sourceLine
          : Polybezier.chain(<Polybezier>[
            sourceLine,
            if (flight?.curve case final curve?) curve,
            targetLine,
          ]);

  late final (Ink, Ink) inks = inksBetween(source, target);

  /// How far along the [route] the line leaves the source, and joins the target.
  double get leaves => sourceLine.length;
  double get lands =>
      flight == null ? 0 : sourceLine.length + (flight?.curve?.length ?? 0);

  /// Whether the travelling line crosses or touches itself in the turn.
  static bool isKnotted(Gate out, Gate into, Flight flight) {
    const near = 6.0; // how much of the lines themselves counts
    const looks = 36, step = 0.75;
    final way = <Offset>[
      ...out.around(near, step, landing: false),
      for (var i = 0; i <= looks; i++) flight.at(i / looks),
      ...into.around(near, step, landing: true),
    ];
    final far = List<double>.filled(way.length, 0);
    for (var i = 1; i < way.length; i++) {
      far[i] = far[i - 1] + (way[i] - way[i - 1]).distance;
    }
    for (var i = 0; i < way.length; i++) {
      for (var j = i + 1; j < way.length; j++) {
        // Two places this far apart along a line that turns no tighter than it should
        // are not within a stroke's width of each other.
        if (far[j] - far[i] > 4.5 &&
            (way[i] - way[j]).distanceSquared < 1.5 * 1.5) {
          return true;
        }
      }
    }
    return false;
  }
}
