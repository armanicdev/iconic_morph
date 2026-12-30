import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import '../icon_geometry.dart';
import '../polybezier.dart';
import 'morph_plan.dart';

/// A place where the travelling line could leave the source or join the target,
/// and the way it would be heading.
final class Gate {
  Gate._(this._line, this._at, {this.reversed = false, this.isUsual = true})
    : point = _line.pointAt(_at),
      heading = reversed ? -_line.tangentAt(_at) : _line.tangentAt(_at);

  final Polybezier _line;

  /// How far along the line this is.
  final double _at;

  /// Where that is, and the way the travelling line goes there.
  final Offset point, heading;

  /// Whether the line is travelled against the way it was drawn.
  final bool reversed;

  /// Whether this is the end that an open line is meant to use: it sets off from
  /// its right-hand one, and is landed on at its left.
  final bool isUsual;

  /// Every gate worth trying: points all round a ring, in both directions, or of
  /// an open line the end it is meant to use, which is the other one with [flip].
  /// With [any], both of them.
  static List<Gate> of(
    Polybezier c, {
    required bool launching,
    bool flip = false,
    bool any = false,
  }) {
    if (c.isClosed) {
      const around = 16;
      return <Gate>[
        for (var i = 0; i < around; i++) ...<Gate>[
          Gate._(c, c.length * i / around),
          Gate._(c, c.length * i / around, reversed: true),
        ],
      ];
    }
    final isDrawnRightward = c.xy[0] <= c.xy[c.xy.length - 2];
    Gate end({required bool reversed}) => Gate._(
      c,
      launching != reversed ? c.length : 0,
      reversed: reversed,
      isUsual: isDrawnRightward != reversed,
    );
    return <Gate>[
      end(reversed: isDrawnRightward == flip),
      if (any) end(reversed: isDrawnRightward != flip),
    ];
  }

  /// The line, opened here and turned to face its way.
  Polybezier get line {
    final opened = _line.isClosed ? _line.startingAt(_at) : _line;
    return reversed ? opened.reversed() : opened;
  }

  /// The points of the line within [reach] of here, a [step] apart: those the
  /// travelling line comes from, or goes to if it is [landing].
  Iterable<Offset> around(
    double reach,
    double step, {
    required bool landing,
  }) sync* {
    final length = _line.length;
    if (!length.isFinite) return; // geometry made by hand may hold anything
    final most = math.min(reach, length) ~/ step;
    for (
      var i = landing ? 1 : most;
      landing ? i <= most : i > 0;
      landing ? i++ : i--
    ) {
      final at = _at + (landing != reversed ? i : -i) * step;
      yield _line.pointAt(_line.isClosed ? at % length : at);
    }
  }

  /// About what the best flight from here to [other] costs, without flying it: its
  /// length, and more for every bit of turning, the less room there is for that.
  double costTo(Gate other) {
    final way = other.point - point;
    final gap = way.distance;
    final dir = gap < 1e-6 ? heading : way / gap;
    double miss(Offset v) => 1 - (v.dx * dir.dx + v.dy * dir.dy);
    final off = miss(heading), late = miss(other.heading);
    return gap + (off * off + late * late) * (1 + 4 / math.max(gap, 1));
  }
}

/// The flight of the travelling line from the end of one shape to the start of the
/// next: a quintic that leaves and arrives with no curvature, swung out to one side
/// by a hump that is flat at both ends, with an optional straight runway at each.
final class Flight {
  Flight._(
    this.from,
    this.heading,
    this.to,
    this.arriving,
    this._numbers, {
    double runway = 0,
    this.cost = 0,
  }) : _p = from + heading * runway,
       _q = to - arriving * runway;

  /// The flight with the numbers of a plan, which are shares of the distance to
  /// cover, all but the [runway].
  factory Flight.shares(
    Offset from,
    Offset heading,
    Offset to,
    Offset arriving, {
    required double launch,
    required double land,
    required double bow,
    required double bias,
    required double runway,
  }) {
    final straight = runway.clamp(0.0, (to - from).distance * 0.45);
    final reach =
        (to - arriving * straight - from - heading * straight).distance;
    return Flight._(from, heading, to, arriving, (
      launch: launch.clamp(0.05, 2.0) * reach,
      land: land.clamp(0.05, 2.0) * reach,
      bow: bow * reach,
      bias: bias.clamp(0.05, 0.95),
    ), runway: straight);
  }

  /// The flight that [plan] describes, or the best there is if that is no graceful
  /// one and the plan leaves it to the engine. It has [room] to turn in, and is of no
  /// use to anyone if it costs more than [most].
  factory Flight.between(
    Offset from,
    Offset heading,
    Offset to,
    Offset arriving,
    IconMorphPlan plan, {
    Rect room = everywhere,
    double most = double.infinity,
  }) {
    final planned = Flight.shares(
      from,
      heading,
      to,
      arriving,
      launch: plan.flightLaunch,
      land: plan.flightLand,
      bow: plan.flightBow,
      bias: plan.flightBias,
      runway: plan.flightRunway,
    );
    final trial = _Trial(planned._p, heading, planned._q, arriving, room);
    final cost = trial.costOf(planned._numbers);
    final straight = (planned._p - from).distance * 2;
    if (!plan.flightContained || trial.strain < 3) {
      return Flight._(
        from,
        heading,
        to,
        arriving,
        planned._numbers,
        runway: straight / 2,
        cost: cost + straight,
      );
    }
    final (numbers, least) = _Trial(
      from,
      heading,
      to,
      arriving,
      room,
    ).best(most);
    return Flight._(from, heading, to, arriving, numbers, cost: least);
  }

  /// All of the icon's box, but for half a stroke, so that the line itself stays
  /// inside.
  static const Rect everywhere = Rect.fromLTRB(
    1,
    1,
    IconGeometry.grid - 1,
    IconGeometry.grid - 1,
  );

  /// The two ends, and the way the line is heading at each.
  final Offset from, heading, to, arriving;

  final _Numbers _numbers;

  /// All there is to be said against it: its length, how much of it bends too
  /// tightly to look at ease, and how far it strays from the room it has.
  final double cost;

  /// The ends of the curved part, and the swing at its peak: the way there, turned a
  /// quarter.
  final Offset _p, _q;
  late final Offset _hump = () {
    final way = _q - _p, reach = way.distance;
    return reach < 1e-6
        ? Offset.zero
        : Offset(-way.dy, way.dx) * (_numbers.bow / reach);
  }();

  /// The place [u] of the way along the curved part.
  Offset at(double u) {
    final (:launch, :land, bow: _, :bias) = _numbers;
    final u2 = u * u, u3 = u2 * u, u4 = u3 * u, u5 = u4 * u;
    return _p * (1 - 10 * u3 + 15 * u4 - 6 * u5) +
        heading * (launch * (u - 6 * u3 + 8 * u4 - 3 * u5)) +
        arriving * (land * (-4 * u3 + 7 * u4 - 3 * u5)) +
        _q * (10 * u3 - 15 * u4 + 6 * u5) +
        _hump * _swing(u, bias);
  }

  Offset _velocityAt(double u) {
    final (:launch, :land, bow: _, :bias) = _numbers;
    final u2 = u * u, u3 = u2 * u, u4 = u3 * u;
    final x = u <= bias ? u / bias : (1 - u) / (1 - bias);
    final swing = 6 * x * (1 - x) * (u <= bias ? 1 / bias : -1 / (1 - bias));
    return (_q - _p) * (30 * u2 - 60 * u3 + 30 * u4) +
        heading * (launch * (1 - 18 * u2 + 32 * u3 - 15 * u4)) +
        arriving * (land * (-12 * u2 + 28 * u3 - 15 * u4)) +
        _hump * swing;
  }

  /// How far the hump is up at [u], when it peaks at [bias].
  static double _swing(double u, double bias) {
    final x = u <= bias ? u / bias : (1 - u) / (1 - bias);
    return x * x * (3 - 2 * x);
  }

  /// The flight as cubics that match its position and velocity at every joint,
  /// or null when there is none to make.
  late final Polybezier? curve = () {
    final (:launch, :land, bow: _, :bias) = _numbers;
    if ((to - from).distance < 1e-6 &&
        math.max(launch, land) <= _Trial.straight) {
      return null;
    }
    final b = PolybezierBuilder(keepDots: false)..moveTo(from.dx, from.dy);
    b.lineTo(_p.dx, _p.dy);
    // The hump changes its formula at the peak, so a joint has to fall there.
    const half = 8;
    var start = _p;
    for (var i = 1; i <= 2 * half; i++) {
      double knot(int i) =>
          i <= half ? bias * i / half : bias + (1 - bias) * (i - half) / half;
      final u0 = knot(i - 1), u1 = knot(i);
      final h = (u1 - u0) / 3;
      final a = start + _velocityAt(u0) * h;
      final end = i == 2 * half ? _q : at(u1);
      final c = end - _velocityAt(u1) * h;
      b.cubicTo(a.dx, a.dy, c.dx, c.dy, end.dx, end.dy);
      start = end;
    }
    b.lineTo(to.dx, to.dy);
    final built = b.finish();
    return built.isEmpty ? null : built.first;
  }();
}

/// How fast a flight sets off and arrives, and how far it swings out to its left, all
/// in viewBox units: the faster, the further it keeps to its heading. And where along
/// the way the swing peaks, 0..1.
typedef _Numbers = ({double launch, double land, double bow, double bias});

/// Tries out flights between two ends to see what there is to be said against them.
final class _Trial {
  _Trial(Offset from, Offset heading, Offset to, Offset arriving, Rect room)
    : px = from.dx,
      py = from.dy,
      ax = heading.dx,
      ay = heading.dy,
      qx = to.dx,
      qy = to.dy,
      bx = arriving.dx,
      by = arriving.dy,
      // Lines that already run outside are not the flight's fault.
      left = math.min(room.left, math.min(from.dx, to.dx)),
      top = math.min(room.top, math.min(from.dy, to.dy)),
      right = math.max(room.right, math.max(from.dx, to.dx)),
      bottom = math.max(room.bottom, math.max(from.dy, to.dy)) {
    final dx = qx - px, dy = qy - py, reach = math.sqrt(dx * dx + dy * dy);
    nx = reach < 1e-6 ? 0 : -dy / reach;
    ny = reach < 1e-6 ? 0 : dx / reach;
  }

  final double px, py, ax, ay, qx, qy, bx, by, left, top, right, bottom;

  /// To the left of the way there.
  late final double nx, ny;

  /// How slowly a flight may leave or arrive at the least, which is as good as
  /// straight.
  static const double straight = 0.2;

  /// Which way to change a flight in search of a better one.
  static const List<_Numbers> _ways = <_Numbers>[
    (launch: 1, land: 0, bow: 0, bias: 0),
    (launch: 0, land: 1, bow: 0, bias: 0),
    (launch: 0, land: 0, bow: 1, bias: 0),
    (launch: 1, land: 1, bow: 0, bias: 0),
    (launch: 1, land: -1, bow: 0, bias: 0),
    (launch: 0, land: 0, bow: 0, bias: 0.05),
  ];

  /// The best flight there is, and what it costs: a few of every kind are tried, and
  /// the best of them is improved on for as long as that gets it anywhere. If it has
  /// no hope of costing less than [most], that is not for long.
  (_Numbers, double) best(double most) {
    var best = (launch: straight, land: straight, bow: 0.0, bias: 0.5);
    var least = costOf(best);
    bool isBetter(double launch, double land, double bow, double bias) {
      final other = (
        launch: math.max(straight, launch),
        land: math.max(straight, land),
        bow: bow,
        bias: bias.clamp(0.1, 0.9),
      );
      final cost = costOf(other, least);
      if (cost >= least) return false;
      best = other;
      least = cost;
      return true;
    }

    for (final launch in const <double>[3, 14]) {
      for (final land in const <double>[3, 14]) {
        for (final bow in const <double>[-5, 0, 5]) {
          isBetter(launch, land, bow, 0.5);
        }
      }
    }
    if (least - 12 > most) return (best, least);
    var step = 3.0;
    for (var i = 0; i < 30 && step > 0.5; i++) {
      var found = false;
      for (final s in <double>[step, -step]) {
        for (final way in _ways) {
          if (isBetter(
            best.launch + s * way.launch,
            best.land + s * way.land,
            best.bow + s * way.bow,
            best.bias + s * way.bias,
          )) {
            found = true;
          }
        }
      }
      if (!found) step /= 2;
    }
    return (best, least);
  }

  static const int _looks = 24;

  /// The four blending functions of the quintic at each place [costOf] looks.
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

  /// How much of the last cost is not length: what there is wrong with the flight.
  double strain = 0;

  /// What the flight with [numbers] costs, or some of that if it is [enough].
  double costOf(_Numbers numbers, [double enough = double.infinity]) {
    const radius = 2.5; // the least that still reads as a curve
    const seen = 0.8; // the least wiggle that shows in a line two units wide
    final (:launch, :land, :bow, :bias) = numbers;
    final basis = _basis;
    var length = 0.0, step = 0.0;
    var x0 = px, y0 = py, wx = ax, wy = ay;
    strain = 0;
    // How far a turn is over what the tightest good curve would make of the way.
    double over(double tx, double ty, double way) {
      final s = (1 - wx * tx - wy * ty) / 2; // half the angle, its sine squared
      if (s <= 0) return 0;
      final angle =
          2 * math.sqrt(s) * (1 + s * (1 / 6 + s * (0.075 + s * 0.045)));
      return math.max(0, angle - way / radius);
    }

    for (var i = 1; i <= _looks; i++) {
      final e = basis[4 * i], f = basis[4 * i + 1] * launch;
      final g = basis[4 * i + 2] * land, h = basis[4 * i + 3];
      final w = Flight._swing(i / _looks, bias) * bow;
      final x = px * e + ax * f + bx * g + qx * h + nx * w;
      final y = py * e + ay * f + by * g + qy * h + ny * w;
      final dx = x - x0, dy = y - y0;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < seen) continue;
      final tx = dx / d, ty = dy / d;
      strain += 12 * over(tx, ty, d);
      final out =
          math.max(0.0, left - x) +
          math.max(0.0, x - right) +
          math.max(0.0, top - y) +
          math.max(0.0, y - bottom);
      if (out > 0) strain += 6 * out * math.min(1, d);
      length += d;
      if (length + strain >= enough) return length + strain;
      step = d;
      x0 = x;
      y0 = y;
      wx = tx;
      wy = ty;
    }
    strain += 12 * over(bx, by, step);
    final dx = qx - x0, dy = qy - y0;
    return length + math.sqrt(dx * dx + dy * dy) + strain;
  }
}
