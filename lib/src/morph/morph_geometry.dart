/// @docImport 'icon_morph.dart';
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../icon_contour.dart';
import '../icon_geometry.dart';
import '../polybezier.dart';
import 'morph_cache.dart';
import 'morph_plan.dart';
import 'path_morph.dart';

/// Everything about a worm morph that does not change from frame to frame: the
/// route the travelling line takes, and the pieces that leave and arrive around
/// it.
///
/// Worked out once for a pair of icons and a plan, however many widgets show
/// them. A frame then costs one cut out of that route and nothing else.
@immutable
class MorphGeometry {
  const MorphGeometry._({
    required Polybezier route,
    required this.lSrc,
    required this.sEntry,
    required this.sourceHero,
    required this.targetHero,
    required this.srcRest,
    required this.flips,
    required this.from,
    required this.to,
  }) : _route = route;

  /// The travelling line's whole path as one curve: along the source line,
  /// through the flight, along the target line.
  final Polybezier _route;

  /// Arc length at which the source line ends and the flight begins.
  final double lSrc;

  /// Arc length at which the flight lands and the target line begins.
  final double sEntry;

  /// Arc length of the whole route.
  double get lTot => _route.length;

  /// The piece of the source icon that travels.
  final IconPiece sourceHero;

  /// The piece of the target icon it becomes.
  final IconPiece targetHero;

  /// The rest of the source icon, which leaves as [IconMorphPlan.exit] says.
  final List<IconPiece> srcRest;

  /// The rest of the target icon, which arrives as [IconMorphPlan.assemble]
  /// says.
  final List<IconPiece> flips;

  /// The icon the morph starts from.
  final IconGeometry from;

  /// The icon it ends on.
  final IconGeometry to;

  /// Edge of the square box the morph is laid out on.
  double get viewBox => to.viewBox;

  /// The point [distance] along the route.
  Offset pointAt(double distance) => _route.pointAt(distance);

  /// The direction of travel [distance] along the route.
  Offset tangentAt(double distance) => _route.tangentAt(distance);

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
    final trip =
        plan.choosesHeroes
            ? _bestTrip(from, to, plan)
            : _plannedTrip(from, to, plan);
    final flight = trip.flight.toCurve();
    return MorphGeometry._(
      route: Polybezier.chain(<Polybezier>[
        trip.source,
        if (flight != null) flight,
        trip.target,
      ]),
      lSrc: trip.source.length,
      sEntry: trip.source.length + (flight?.length ?? 0),
      sourceHero: from.pieces[trip.sourceAt],
      targetHero: to.pieces[trip.targetAt],
      srcRest: _without(from.pieces, trip.sourceAt),
      flips: _without(to.pieces, trip.targetAt),
      from: from,
      to: to,
    );
  }

  /// The trip a plan spells out.
  static _Trip _plannedTrip(
    IconGeometry from,
    IconGeometry to,
    IconMorphPlan plan,
  ) {
    final sourceAt = plan.resolveSource(_outlines(from));
    final targetAt = plan.resolveHeroTarget(_outlines(to));
    final (source, target) = _heroLines(
      from.pieces[sourceAt].outline.curve,
      to.pieces[targetAt].outline.curve,
      plan,
    );
    return _Trip(
      sourceAt,
      targetAt,
      source,
      target,
      _Flight.between(
        source.pointAt(source.length),
        source.tangentAt(source.length),
        target.pointAt(0),
        target.tangentAt(0),
        plan,
      ),
    );
  }

  /// The trip that looks best when the plan leaves it open: between two lines
  /// worth watching, by a flight with room to be graceful.
  ///
  /// Every way of leaving a good source line and joining a good target line is
  /// judged roughly, and the most promising few are flown to see.
  static _Trip _bestTrip(
    IconGeometry from,
    IconGeometry to,
    IconMorphPlan plan,
  ) {
    // Long lines make the best travellers. Setting off from low in the icon is
    // the signature, so it counts for something too.
    double leaving(IconPiece p) =>
        0.3 * (p.centroid - IconMorphPlan.kSourceAnchor).distance -
        0.35 * math.min(p.outline.length, 24);
    double joining(IconPiece p) => -0.45 * math.min(p.outline.length, 24);
    List<int> shortlist(List<IconPiece> pieces, double Function(IconPiece) by) {
      final order = List<int>.generate(pieces.length, (i) => i)..sort((a, b) {
        final d = by(pieces[a]).compareTo(by(pieces[b]));
        return d != 0 ? d : a.compareTo(b);
      });
      // A dot has nothing to travel with, so only an icon of dots offers one.
      final lines = order.where((i) => pieces[i].outline.length > 2);
      return (lines.isEmpty ? order : lines).take(4).toList();
    }

    final rough = <(double, int, int, _Gate, _Gate)>[];
    final landings = <int, List<_Gate>>{};
    for (final i in shortlist(from.pieces, leaving)) {
      final source = from.pieces[i];
      final out = _Gate.of(source.outline.curve, launching: true, any: true);
      for (final j in shortlist(to.pieces, joining)) {
        final target = to.pieces[j];
        final into =
            landings[j] ??= _Gate.of(
              target.outline.curve,
              launching: false,
              any: true,
            );
        final worth = leaving(source) + joining(target);
        // The best way in from each way out. The few that cost least go on to
        // be flown: the very cheapest may turn out to have no room to turn.
        final ways = <(double, int, int, _Gate, _Gate)>[
          for (final a in out)
            () {
              var least = double.infinity;
              var b = into.first;
              for (final other in into) {
                final cost = a.costTo(other);
                if (cost >= least) continue;
                least = cost;
                b = other;
              }
              return (worth + least, i, j, a, b);
            }(),
        ]..sort((a, b) => a.$1.compareTo(b.$1));
        rough.addAll(ways.take(4));
      }
    }
    rough.sort((a, b) => a.$1.compareTo(b.$1));

    _Trip? best;
    var least = double.infinity;
    for (final (cost, i, j, a, b) in rough) {
      // They come cheapest first and strain only adds, so this is the end.
      if (best != null && cost >= least) break;
      final flight = _Flight.between(
        a.point,
        a.heading,
        b.point,
        b.heading,
        plan,
      );
      final total = cost + flight.strain;
      if (best != null && total >= least) continue;
      least = total;
      best = _Trip(
        i,
        j,
        a.open(from.pieces[i].outline.curve),
        b.open(to.pieces[j].outline.curve),
        flight,
      );
    }
    return best!;
  }

  static List<IconContour> _outlines(IconGeometry g) => <IconContour>[
    for (final p in g.pieces) p.outline,
  ];

  static List<T> _without<T>(List<T> items, int index) => <T>[
    for (var i = 0; i < items.length; i++)
      if (i != index) items[i],
  ];

  /// The two lines the morph travels between, each running the way it does:
  /// the source toward the end the head launches from, the target from the end
  /// it lands on.
  static ({List<Offset> src, List<Offset> dst}) resolveHeroLines(
    IconGeometry from,
    IconGeometry to,
    IconMorphPlan plan,
  ) {
    final trip =
        plan.choosesHeroes
            ? _bestTrip(from, to, plan)
            : _plannedTrip(from, to, plan);
    List<Offset> points(Polybezier c) =>
        PathMorph.resampleContour(contourAlong(c), plan.samples);
    return (src: points(trip.source), dst: points(trip.target));
  }

  /// Orients the hero lines for travel.
  ///
  /// An open line launches from its right-hand end and is landed on at its
  /// left, unless the plan flips it. That is a convention, and for a nearly
  /// vertical line an arbitrary one, which is what the plan's flips are for.
  ///
  /// A ring has no ends at all, only wherever its author happened to start
  /// drawing. So it is opened at the point, and run in the direction, that
  /// gives the flight the most natural way across. Flipping it sends the line
  /// round the other way.
  static (Polybezier, Polybezier) _heroLines(
    Polybezier source,
    Polybezier target,
    IconMorphPlan plan,
  ) {
    Polybezier rightward(Polybezier c) =>
        c.xy[0] <= c.xy[c.xy.length - 2] ? c : c.reversed();
    var src = source.isClosed ? source : rightward(source);
    var dst = target.isClosed ? target : rightward(target);
    if (plan.flipSource && !src.isClosed) src = src.reversed();
    if (plan.flipTarget && !dst.isClosed) dst = dst.reversed();
    if (!src.isClosed && !dst.isClosed) return (src, dst);

    final leaving = _Gate.of(src, launching: true);
    final landing = _Gate.of(dst, launching: false);
    var best = double.infinity;
    var out = leaving.first, into = landing.first;
    for (final a in leaving) {
      for (final b in landing) {
        final cost = a.costTo(b);
        if (cost < best) {
          best = cost;
          out = a;
          into = b;
        }
      }
    }
    final opened = out.open(src), joined = into.open(dst);
    return (
      plan.flipSource && src.isClosed ? opened.reversed() : opened,
      plan.flipTarget && dst.isClosed ? joined.reversed() : joined,
    );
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
    final flight = _Flight(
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
    if (flight.isPointless) return <Offset>[from, to];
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
  Polybezier get route => _route;
}

/// Which lines travel, opened and turned the way they do, and the flight that
/// joins them.
final class _Trip {
  const _Trip(
    this.sourceAt,
    this.targetAt,
    this.source,
    this.target,
    this.flight,
  );

  final int sourceAt, targetAt;
  final Polybezier source, target;
  final _Flight flight;
}

/// A place where the travelling line could leave the source or join the target,
/// and the way it would be heading.
final class _Gate {
  const _Gate(this.at, this.point, this.heading, {this.reversed = false});

  /// How far round a ring this is; meaningless for an open line.
  final double at;
  final Offset point;
  final Offset heading;

  /// Whether the line is travelled against the way it was drawn.
  final bool reversed;

  /// Every gate worth trying: points all round a ring, in both directions, or
  /// the one end of an open line that its direction makes the launch or the
  /// landing. With [any], its other end as well.
  static List<_Gate> of(
    Polybezier c, {
    required bool launching,
    bool any = false,
  }) {
    if (!c.isClosed) {
      final end = launching ? c.length : 0.0;
      final other = c.length - end;
      return <_Gate>[
        _Gate(end, c.pointAt(end), c.tangentAt(end)),
        if (any)
          _Gate(other, c.pointAt(other), -c.tangentAt(other), reversed: true),
      ];
    }
    const around = 16;
    return <_Gate>[
      for (var i = 0; i < around; i++) ..._both(c, c.length * i / around),
    ];
  }

  static List<_Gate> _both(Polybezier c, double at) {
    final point = c.pointAt(at), way = c.tangentAt(at);
    return <_Gate>[
      _Gate(at, point, way),
      _Gate(at, point, -way, reversed: true),
    ];
  }

  /// How awkward the trip from here to [other] would be: its length, made worse
  /// by every bit of turning needed to set off and to line up again.
  double costTo(_Gate other) {
    final way = other.point - point;
    final gap = way.distance;
    // Lines that nearly touch leave no room to turn, so heading matters most.
    final reach = math.max(gap, 4.0);
    final dir = gap < 1e-6 ? heading : way / gap;
    double miss(Offset v) => 1 - (v.dx * dir.dx + v.dy * dir.dy);
    return gap + reach * (0.6 * miss(heading) + 0.6 * miss(other.heading));
  }

  /// [c] opened at this gate and turned to face its way.
  Polybezier open(Polybezier c) {
    final opened = c.isClosed ? c.startingAt(at) : c;
    return reversed ? opened.reversed() : opened;
  }
}

/// The flight between the two lines: a quintic that leaves and arrives with no
/// curvature, swung out to one side by a hump that is flat at both ends, with
/// an optional straight runway at each.
final class _Flight {
  _Flight(
    this.from,
    this.heading,
    this.to,
    this.arriving, {
    required double launch,
    required double land,
    required double bow,
    required double bias,
    required double runway,
    double? strain,
  }) : gap = (to - from).distance,
       bias = bias.clamp(0.05, 0.95),
       _strain = strain {
    final r = runway.clamp(0.0, gap * 0.45);
    p = from + heading * r;
    q = to - arriving * r;
    final chord = q - p;
    final reach = chord.distance;
    v0 = heading * (launch.clamp(0.05, 2.0) * reach);
    v1 = arriving * (land.clamp(0.05, 2.0) * reach);
    hump =
        reach < 1e-6
            ? Offset.zero
            : Offset(-chord.dy, chord.dx) * bow; // the chord turned a quarter
  }

  /// The flight [plan] asks for if it can be flown gracefully, and otherwise
  /// the most graceful one there is.
  ///
  /// A long launch and a wide bow are what make a flight worth watching. But
  /// between lines that lie close, or near an edge, the very same numbers tie
  /// the path in a knot or throw it out of the picture, over whatever sits next
  /// to the icon. So gentler launches are tried too, and bows to the other side.
  /// Where not even those leave room to turn, the line folds over instead.
  factory _Flight.between(
    Offset from,
    Offset heading,
    Offset to,
    Offset arriving,
    IconMorphPlan plan,
  ) {
    _Flight fly(double k, double side, {double? strain}) => _Flight(
      from,
      heading,
      to,
      arriving,
      launch: plan.flightLaunch * k,
      land: plan.flightLand * k,
      bow: plan.flightBow * k * side,
      bias: plan.flightBias,
      runway: plan.flightRunway * k,
      strain: strain,
    );

    var best = fly(1, 1);
    if (!plan.flightContained || best.strain < 0.5) return best;
    for (final k in const <double>[1, 0.75, 0.5, 0.3, 0.15]) {
      for (final side in const <double>[1, 0, -1]) {
        final other = fly(k, side);
        // Changing the plan has to be worth it.
        if (other.strain + 0.25 * (2 - k) < best.strain) best = other;
      }
    }
    // It says no more for or against these two lines than the knot did.
    return best._isKnot ? fly(0.1, 0, strain: best.strain) : best;
  }

  final Offset from, heading, to, arriving;
  final double gap, bias;

  /// Ends of the curved part, the velocities there, and the hump at its peak.
  late final Offset p, q, v0, v1, hump;

  /// The ends coincide: there is nowhere to fly.
  bool get isPointless => gap < 1e-6;

  Offset at(double u) {
    final u2 = u * u, u3 = u2 * u, u4 = u3 * u, u5 = u4 * u;
    final swing =
        u <= bias
            ? MorphGeometry.smooth01(u / bias)
            : MorphGeometry.smooth01((1 - u) / (1 - bias));
    return p * (1 - 10 * u3 + 15 * u4 - 6 * u5) +
        v0 * (u - 6 * u3 + 8 * u4 - 3 * u5) +
        v1 * (-4 * u3 + 7 * u4 - 3 * u5) +
        q * (10 * u3 - 15 * u4 + 6 * u5) +
        hump * swing;
  }

  Offset _velocityAt(double u) {
    final u2 = u * u, u3 = u2 * u, u4 = u3 * u;
    final x = u <= bias ? u / bias : (1 - u) / (1 - bias);
    final swing = 6 * x * (1 - x) * (u <= bias ? 1 / bias : -1 / (1 - bias));
    return (q - p) * (30 * u2 - 60 * u3 + 30 * u4) +
        v0 * (1 - 18 * u2 + 32 * u3 - 15 * u4) +
        v1 * (-12 * u2 + 28 * u3 - 15 * u4) +
        hump * swing;
  }

  /// How hard the flight is to look at: how far it strays outside the icon, and
  /// how much of it bends too tightly for the line to be seen turning.
  late final double strain = _strain ?? _judge();
  final double? _strain;

  /// Whether the line turns back within its own width, and so touches itself and
  /// comes out as a blob. Known once [strain] is.
  bool _isKnot = false;

  static const int _looks = 24;

  /// The four blending functions of the quintic at each place [_judge] looks.
  static final Float64List _basis = () {
    final out = Float64List(4 * (_looks + 1));
    for (var i = 0; i <= _looks; i++) {
      final u = i / _looks, u3 = u * u * u, u4 = u3 * u, u5 = u4 * u;
      out[4 * i] = 1 - 10 * u3 + 15 * u4 - 6 * u5;
      out[4 * i + 1] = u - 6 * u3 + 8 * u4 - 3 * u5;
      out[4 * i + 2] = -4 * u3 + 7 * u4 - 3 * u5;
      out[4 * i + 3] = 10 * u3 - 15 * u4 + 6 * u5;
    }
    return out;
  }();

  double _judge() {
    if (isPointless) return 0;
    const edge = 1.0; // half a stroke, so the line itself stays inside
    const tightest = 1.8; // the least radius that still reads as a curve
    const touching = 1.0; // that at which the inside of a stroke closes up
    const box = IconGeometry.grid - edge;
    // Lines that already run outside are not the flight's fault.
    final left = math.min(edge, math.min(from.dx, to.dx));
    final top = math.min(edge, math.min(from.dy, to.dy));
    final right = math.max(box, math.max(from.dx, to.dx));
    final bottom = math.max(box, math.max(from.dy, to.dy));
    final px = p.dx, py = p.dy, qx = q.dx, qy = q.dy;
    final ax = v0.dx, ay = v0.dy, bx = v1.dx, by = v1.dy;
    final hx = hump.dx, hy = hump.dy;

    var bends = 0.0, strays = 0.0, tied = 0.0, tiedAlong = 0.0;
    var x0 = from.dx, y0 = from.dy, wx = heading.dx, wy = heading.dy;
    for (var i = 0; i <= _looks; i++) {
      final e = _basis[4 * i], f = _basis[4 * i + 1];
      final g = _basis[4 * i + 2], h = _basis[4 * i + 3];
      final u = i / _looks;
      final w = u <= bias ? u / bias : (1 - u) / (1 - bias);
      final swing = w * w * (3 - 2 * w);
      final x = px * e + ax * f + bx * g + qx * h + hx * swing;
      final y = py * e + ay * f + by * g + qy * h + hy * swing;
      final dx = x - x0, dy = y - y0;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < 1e-6) continue;
      final nx = dx / d, ny = dy / d;
      // How far this turn is over what the tightest good curve would make of
      // the distance. Over small angles the sine is the angle; past a right
      // angle it is a corner however it is measured.
      final cos = wx * nx + wy * ny, sin = (wx * ny - wy * nx).abs();
      final turn = cos > 0 ? sin * (1 + 0.17 * sin * sin) : 3 - sin;
      if (turn > d / tightest) bends += turn - d / tightest;
      if (turn > d / touching) {
        tied += turn;
        tiedAlong += d;
      }
      final out =
          math.max(0.0, left - x) +
          math.max(0.0, x - right) +
          math.max(0.0, top - y) +
          math.max(0.0, y - bottom);
      if (out > 0) strays += out * math.min(1, d);
      x0 = x;
      y0 = y;
      wx = nx;
      wy = ny;
    }
    // A corner is no knot. The whole of its turn is in one spot.
    _isKnot = tied > 1.4 && tiedAlong > 0.3;
    return 3 * bends + 6 * strays;
  }

  /// The flight as cubics that match its position and velocity at every joint,
  /// or null when there is none to make.
  Polybezier? toCurve() {
    if (isPointless) return null;
    final b = PolybezierBuilder(keepDots: false)..moveTo(from.dx, from.dy);
    b.lineTo(p.dx, p.dy);
    // The hump changes its formula at the peak, so a joint has to fall there.
    const half = 8;
    var start = p;
    for (var i = 1; i <= 2 * half; i++) {
      double knot(int i) =>
          i <= half ? bias * i / half : bias + (1 - bias) * (i - half) / half;
      final u0 = knot(i - 1), u1 = knot(i);
      final h = (u1 - u0) / 3;
      final a = start + _velocityAt(u0) * h;
      final end = i == 2 * half ? q : at(u1);
      final c = end - _velocityAt(u1) * h;
      b.cubicTo(a.dx, a.dy, c.dx, c.dy, end.dx, end.dy);
      start = end;
    }
    b.lineTo(to.dx, to.dy);
    final built = b.finish();
    return built.isEmpty ? null : built.first;
  }
}
