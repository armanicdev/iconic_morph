// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'projection_3d.dart';
import 'svg/svg_icon.dart' show SvgTransform;
import 'svg/svg_path.dart';

/// A contour as a chain of cubic Béziers, and everything an animation asks of
/// one: how long it is, the point some way along it, any stretch of it, and its
/// outline under a projection.
///
/// Working on the curves themselves rather than on a flattened copy is what
/// keeps a moving glyph as crisp as a still one at any size, and it is cheaper
/// too: a rounded square is eight segments instead of a hundred short lines, so
/// there is an order of magnitude less to hand to the canvas and far less for
/// the rasterizer to join.
///
/// Immutable, in packed storage, with nothing allocated by any per-frame call.
final class Polybezier {
  Polybezier._(this.xy, this.straight, this.isClosed) {
    _measure();
  }

  /// A chain of straight lines through [points].
  factory Polybezier.through(List<Offset> points, {bool isClosed = false}) {
    final b = PolybezierBuilder();
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      i == 0 ? b.moveTo(p.dx, p.dy) : b.lineTo(p.dx, p.dy);
    }
    if (isClosed) b.close();
    final built = b.finish();
    if (built.isNotEmpty) return built.first;
    final p = points.isEmpty ? Offset.zero : points.first;
    return Polybezier._(
      Float64List(8)
        ..[0] = p.dx
        ..[1] = p.dy
        ..[2] = p.dx
        ..[3] = p.dy
        ..[4] = p.dx
        ..[5] = p.dy
        ..[6] = p.dx
        ..[7] = p.dy,
      Uint8List(1)..[0] = 1,
      false,
    );
  }

  /// This contour at [k] times its size, about the origin.
  Polybezier scaled(double k) => Polybezier._(
    Float64List.fromList(<double>[for (final v in xy) v * k]),
    straight,
    isClosed,
  );

  /// This contour, moved [by] so much.
  Polybezier moved(Offset by) => Polybezier._(
    Float64List.fromList(<double>[
      for (var i = 0; i < xy.length; i++) xy[i] + (i.isEven ? by.dx : by.dy),
    ]),
    straight,
    isClosed,
  );

  /// This contour after a quarter turn [about] a point.
  Polybezier turned(Offset about, {required bool isClockwise}) {
    final way = isClockwise ? 1 : -1;
    return Polybezier._(
      Float64List.fromList(<double>[
        for (var i = 0; i < xy.length; i += 2) ...<double>[
          about.dx - way * (xy[i + 1] - about.dy),
          about.dy + way * (xy[i] - about.dx),
        ],
      ]),
      straight,
      isClosed,
    );
  }

  /// Whether this is [other], point for point and handle for handle, give or take
  /// [tolerance].
  bool isNear(Polybezier other, double tolerance) {
    if (other.xy.length != xy.length) return false;
    for (var i = 0; i < xy.length; i++) {
      if ((xy[i] - other.xy[i]).abs() > tolerance) return false;
    }
    return true;
  }

  /// `6n + 2` doubles: the start point, then handle, handle, end per segment.
  final Float64List xy;

  /// One flag per segment, 1 where it is a straight line.
  final Uint8List straight;

  /// Whether the contour returns to its start. The closing edge is an ordinary
  /// segment, so the length and every walk include it.
  final bool isClosed;

  /// `n + 1` running arc lengths: `lengths[i]` is how far segment `i` starts
  /// from the beginning.
  late final Float64List lengths;

  /// The centre of mass of the line, each stretch weighing what it measures, so
  /// it does not depend on how the curve happens to be cut into segments.
  late final Offset centroid;

  int get segments => straight.length;
  double get length => lengths[segments];

  /// The tight bounding box of the curve itself, not of its handles.
  late final Rect bounds = _computeBounds();

  /// The whole contour as a path, built once. Shared: draw it, never add to it.
  late final Path path = () {
    final p = Path();
    appendTo(p);
    return p;
  }();

  // ── measuring ─────────────────────────────────────────────────────────────

  // Eight-point Gauss–Legendre quadrature on 0..1. For the arcs and soft
  // corners icons are made of it is exact to well under a thousandth of a unit.
  static const List<double> _node = <double>[
    0.0198550717512319, 0.1016667612931866, 0.2372337950418355, //
    0.4082826787521751, 0.5917173212478249, 0.7627662049581645,
    0.8983332387068134, 0.9801449282487681,
  ];
  static const List<double> _weight = <double>[
    0.0506142681451881, 0.1111905172266872, 0.1568533229389436, //
    0.1813418916891810, 0.1813418916891810, 0.1568533229389436,
    0.1111905172266872, 0.0506142681451881,
  ];

  void _measure() {
    final n = segments;
    final out = Float64List(n + 1);
    var total = 0.0, mx = 0.0, my = 0.0;
    for (var k = 0; k < n; k++) {
      final i = 6 * k;
      final x0 = xy[i], y0 = xy[i + 1], x3 = xy[i + 6], y3 = xy[i + 7];
      if (straight[k] == 1) {
        final dx = x3 - x0, dy = y3 - y0;
        final l = math.sqrt(dx * dx + dy * dy);
        total += l;
        mx += l * (x0 + x3) / 2;
        my += l * (y0 + y3) / 2;
      } else {
        final x1 = xy[i + 2], y1 = xy[i + 3], x2 = xy[i + 4], y2 = xy[i + 5];
        // The curve as a·t³ + b·t² + c·t + p₀.
        final cx = 3 * (x1 - x0), cy = 3 * (y1 - y0);
        final bx = 3 * (x2 - x1) - cx, by = 3 * (y2 - y1) - cy;
        final ax = x3 - x0 - cx - bx, ay = y3 - y0 - cy - by;
        for (var j = 0; j < 8; j++) {
          final t = _node[j];
          final dx = (3 * ax * t + 2 * bx) * t + cx;
          final dy = (3 * ay * t + 2 * by) * t + cy;
          final l = _weight[j] * math.sqrt(dx * dx + dy * dy);
          total += l;
          mx += l * (((ax * t + bx) * t + cx) * t + x0);
          my += l * (((ay * t + by) * t + cy) * t + y0);
        }
      }
      out[k + 1] = total;
    }
    lengths = out;
    centroid =
        total > 0 ? Offset(mx / total, my / total) : Offset(xy[0], xy[1]);
  }

  static double _cubicLength(
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    final cx = 3 * (x1 - x0), cy = 3 * (y1 - y0);
    final bx = 6 * (x2 - x1) - 2 * cx, by = 6 * (y2 - y1) - 2 * cy;
    final ax = 3 * (x3 - x0) - 1.5 * bx - 3 * cx;
    final ay = 3 * (y3 - y0) - 1.5 * by - 3 * cy;
    var sum = 0.0;
    for (var j = 0; j < 8; j++) {
      final t = _node[j];
      final dx = (ax * t + bx) * t + cx, dy = (ay * t + by) * t + cy;
      sum += _weight[j] * math.sqrt(dx * dx + dy * dy);
    }
    return sum;
  }

  Rect _computeBounds() {
    var left = xy[0], right = left, top = xy[1], bottom = top;
    void take(double x, double y) {
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }

    for (var k = 0; k < segments; k++) {
      final i = 6 * k;
      take(xy[i + 6], xy[i + 7]);
      if (straight[k] == 1) continue;
      for (var axis = 0; axis < 2; axis++) {
        final p0 = xy[i + axis], p1 = xy[i + 2 + axis];
        final p2 = xy[i + 4 + axis], p3 = xy[i + 6 + axis];
        // Turning points of this axis: roots of the derivative's quadratic.
        final a = p3 - 3 * p2 + 3 * p1 - p0;
        final b = 2 * (p2 - 2 * p1 + p0);
        final c = p1 - p0;
        void turn(double t) {
          if (t <= 0 || t >= 1) return;
          final u = 1 - t;
          final v =
              u * u * u * p0 +
              3 * u * u * t * p1 +
              3 * u * t * t * p2 +
              t * t * t * p3;
          axis == 0 ? take(v, top) : take(left, v);
        }

        if (a.abs() < 1e-9) {
          if (b.abs() > 1e-9) turn(-c / b);
        } else {
          final disc = b * b - 4 * a * c;
          if (disc >= 0) {
            final root = math.sqrt(disc);
            turn((-b - root) / (2 * a));
            turn((-b + root) / (2 * a));
          }
        }
      }
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// The segment holding arc length [s].
  int _segmentAt(double s) {
    var lo = 0, hi = segments - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      lengths[mid + 1] < s ? lo = mid + 1 : hi = mid;
    }
    return lo;
  }

  /// The curve parameter at which segment [k] has covered [along] of its own
  /// length: Newton's method on the arc-length integral, kept inside a bracket
  /// so a near-cusp cannot throw it off the segment.
  double _parameterAt(int k, double along) {
    final whole = lengths[k + 1] - lengths[k];
    if (along <= 0 || whole <= 0) return 0;
    if (along >= whole) return 1;
    var t = along / whole;
    if (straight[k] == 1) return t;

    final i = 6 * k;
    final x0 = xy[i], y0 = xy[i + 1], x1 = xy[i + 2], y1 = xy[i + 3];
    final x2 = xy[i + 4], y2 = xy[i + 5], x3 = xy[i + 6], y3 = xy[i + 7];
    // The derivative as a·t² + b·t + c.
    final cx = 3 * (x1 - x0), cy = 3 * (y1 - y0);
    final bx = 6 * (x2 - x1) - 2 * cx, by = 6 * (y2 - y1) - 2 * cy;
    final ax = 3 * (x3 - x0) - 1.5 * bx - 3 * cx;
    final ay = 3 * (y3 - y0) - 1.5 * by - 3 * cy;

    var lo = 0.0, hi = 1.0;
    for (var round = 0; round < 8; round++) {
      var covered = 0.0;
      for (var j = 0; j < 8; j++) {
        final u = t * _node[j];
        final dx = (ax * u + bx) * u + cx, dy = (ay * u + by) * u + cy;
        covered += _weight[j] * math.sqrt(dx * dx + dy * dy);
      }
      final miss = covered * t - along;
      if (miss.abs() < 1e-6) break;
      miss > 0 ? hi = t : lo = t;
      final dx = (ax * t + bx) * t + cx, dy = (ay * t + by) * t + cy;
      final speed = math.sqrt(dx * dx + dy * dy);
      final next = speed > 1e-9 ? t - miss / speed : -1.0;
      t = next > lo && next < hi ? next : (lo + hi) / 2;
    }
    return t;
  }

  /// The point [s] along the contour, clamped to its ends.
  Offset pointAt(double s) {
    final k = _segmentAt(s);
    final t = _parameterAt(k, s - lengths[k]);
    final i = 6 * k, u = 1 - t;
    if (straight[k] == 1) {
      return Offset(xy[i] * u + xy[i + 6] * t, xy[i + 1] * u + xy[i + 7] * t);
    }
    final a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;
    return Offset(
      a * xy[i] + b * xy[i + 2] + c * xy[i + 4] + d * xy[i + 6],
      a * xy[i + 1] + b * xy[i + 3] + c * xy[i + 5] + d * xy[i + 7],
    );
  }

  /// The unit direction of travel [s] along the contour.
  Offset tangentAt(double s) {
    final k = _segmentAt(s);
    final t = _parameterAt(k, s - lengths[k]);
    final i = 6 * k, u = 1 - t;
    if (straight[k] == 0) {
      final a = u * u, b = 2 * u * t, c = t * t;
      final v = Offset(
        a * (xy[i + 2] - xy[i]) +
            b * (xy[i + 4] - xy[i + 2]) +
            c * (xy[i + 6] - xy[i + 4]),
        a * (xy[i + 3] - xy[i + 1]) +
            b * (xy[i + 5] - xy[i + 3]) +
            c * (xy[i + 7] - xy[i + 5]),
      );
      final d = v.distance;
      if (d > 1e-9) return v / d;
      // A handle sitting on its own end point. The other one gives the way.
      final w =
          t < 0.5
              ? Offset(xy[i + 4] - xy[i], xy[i + 5] - xy[i + 1])
              : Offset(xy[i + 6] - xy[i + 2], xy[i + 7] - xy[i + 3]);
      final e = w.distance;
      if (e > 1e-9) return w / e;
    }
    final v = Offset(xy[i + 6] - xy[i], xy[i + 7] - xy[i + 1]);
    final d = v.distance;
    return d > 1e-9 ? v / d : const Offset(1, 0);
  }

  /// [count] points spaced evenly by arc length, both ends included, packed as
  /// x, y pairs.
  Float64List sample(int count) {
    final out = Float64List(count * 2);
    for (var i = 0; i < count; i++) {
      final p = pointAt(count == 1 ? 0 : length * i / (count - 1));
      out[2 * i] = p.dx;
      out[2 * i + 1] = p.dy;
    }
    return out;
  }

  /// [count] points spaced nearly evenly, both ends included: close enough for
  /// comparing outlines with each other, at a fraction of what [sample] costs.
  Float64List roughSample(int count) {
    // Walk the curve as short chords, dropping a point each time another equal
    // share of the length has gone by.
    final out = Float64List(count * 2);
    final gap = length / (count - 1);
    out[0] = xy[0];
    out[1] = xy[1];
    var next = 1;
    for (var k = 0; k < segments && next < count - 1; k++) {
      final end = lengths[k + 1];
      if (gap * next > end) continue;
      final n = _chop(k);
      // What the chords fall short of the curve is shared out among them.
      final span = end - lengths[k], chords = _chords[3 * n + 2];
      final stretch = chords > 0 ? span / chords : 0.0;
      var at = lengths[k];
      for (var j = 3; j <= 3 * n && next < count - 1; j += 3) {
        final from = at;
        at = j == 3 * n ? end : lengths[k] + _chords[j + 2] * stretch;
        final px = _chords[j - 3], py = _chords[j - 2];
        while (next < count - 1 && gap * next <= at) {
          final f = at > from ? (gap * next - from) / (at - from) : 0.0;
          out[2 * next] = px + (_chords[j] - px) * f;
          out[2 * next + 1] = py + (_chords[j + 1] - py) * f;
          next++;
        }
      }
    }
    for (; next < count; next++) {
      out[2 * next] = xy[xy.length - 2];
      out[2 * next + 1] = xy[xy.length - 1];
    }
    return out;
  }

  /// Cuts segment [k] into chords, puts the ends of them into [_chords] as x, y
  /// and the length so far, and answers how many there are.
  int _chop(int k) {
    final i = 6 * k;
    final n = straight[k] == 1 ? 1 : _cuts;
    var x = xy[i], y = xy[i + 1], so = 0.0;
    _chords[0] = x;
    _chords[1] = y;
    for (var j = 1; j <= n; j++) {
      final px = x, py = y;
      if (j == n) {
        x = xy[i + 6];
        y = xy[i + 7];
      } else {
        final t = j / n, u = 1 - t;
        final a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t;
        final d = t * t * t;
        x = a * xy[i] + b * xy[i + 2] + c * xy[i + 4] + d * xy[i + 6];
        y = a * xy[i + 1] + b * xy[i + 3] + c * xy[i + 5] + d * xy[i + 7];
      }
      so += math.sqrt((x - px) * (x - px) + (y - py) * (y - py));
      _chords[3 * j] = x;
      _chords[3 * j + 1] = y;
      _chords[3 * j + 2] = so;
    }
    return n;
  }

  static const int _cuts = 6;
  static final Float64List _chords = Float64List(3 * _cuts + 3);

  /// The joints of as many chords as it takes to stray from the curve by no more
  /// than [give].
  Float64List flattened(double give) => flatten(xy, straight, give);

  /// The same of a contour of which there is no more than its [xy], and which of
  /// its segments are [straight].
  static Float64List flatten(Float64List xy, Uint8List straight, double give) {
    final out = <double>[xy[0], xy[1]];
    for (var k = 0; k < straight.length; k++) {
      final i = 6 * k;
      if (straight[k] == 1) {
        out.addAll(<double>[xy[i + 6], xy[i + 7]]);
        continue;
      }
      // How far each three handles in a row are from lying evenly on a line bounds
      // how far the curve bends away from one.
      double bend(int a) {
        final x = xy[i + a] - 2 * xy[i + a + 2] + xy[i + a + 4];
        final y = xy[i + a + 1] - 2 * xy[i + a + 3] + xy[i + a + 5];
        return math.sqrt(x * x + y * y);
      }

      final n =
          math
              .sqrt(0.75 * math.max(bend(0), bend(2)) / give)
              .clamp(1.0, 64.0)
              .ceil();
      for (var j = 1; j < n; j++) {
        final t = j / n, u = 1 - t;
        final a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t;
        final d = t * t * t;
        for (var axis = 0; axis < 2; axis++) {
          out.add(
            a * xy[i + axis] +
                b * xy[i + 2 + axis] +
                c * xy[i + 4 + axis] +
                d * xy[i + 6 + axis],
          );
        }
      }
      out.addAll(<double>[xy[i + 6], xy[i + 7]]);
    }
    return Float64List.fromList(out);
  }

  // ── drawing ───────────────────────────────────────────────────────────────

  /// Adds the whole contour to [out].
  void appendTo(Path out) {
    out.moveTo(xy[0], xy[1]);
    final n = segments;
    for (var k = 0; k < n; k++) {
      // close() draws a straight closing edge itself, with a proper join.
      if (isClosed && k == n - 1 && straight[k] == 1 && n > 1) break;
      _appendSegment(out, k);
    }
    if (isClosed) out.close();
  }

  void _appendSegment(Path out, int k) {
    final i = 6 * k;
    if (straight[k] == 1) {
      out.lineTo(xy[i + 6], xy[i + 7]);
    } else {
      out.cubicTo(
        xy[i + 2],
        xy[i + 3],
        xy[i + 4],
        xy[i + 5],
        xy[i + 6],
        xy[i + 7],
      );
    }
  }

  /// Adds the stretch between arc lengths [from] and [to] to [out], cutting the
  /// curve exactly at both ends. Covering the whole of a closed contour closes
  /// it, so the seam gets a join rather than two caps. Returns whether anything
  /// was added.
  bool appendRange(Path out, double from, double to) {
    final total = length;
    final a = from <= 0 ? 0.0 : from;
    final b = to >= total ? total : to;
    if (!(b - a > 1e-9)) return false;
    if (a == 0 && b == total) {
      appendTo(out);
      return true;
    }
    final first = _segmentAt(a);
    final last = _segmentAt(b);
    final t0 = _parameterAt(first, a - lengths[first]);
    final t1 = _parameterAt(last, b - lengths[last]);
    _cut(first, t0, first == last ? t1 : 1);
    out.moveTo(_part[0], _part[1]);
    _appendPart(out);
    for (var k = first + 1; k < last; k++) {
      _appendSegment(out, k);
    }
    if (last > first && t1 > 0) {
      _cut(last, 0, t1);
      _appendPart(out);
    }
    return true;
  }

  static void _appendPart(Path out) {
    if (_partIsLine) {
      out.lineTo(_part[6], _part[7]);
    } else {
      out.cubicTo(_part[2], _part[3], _part[4], _part[5], _part[6], _part[7]);
    }
  }

  /// Adds the contour to [out] as seen through [view].
  ///
  /// A cubic under perspective is a rational curve, which a path cannot hold.
  /// Scaling each projected handle by its ratio of depths gives the polynomial
  /// cubic that leaves and arrives with the same position, direction and speed.
  /// At the gentle perspective an icon turns in, the two are the same curve to
  /// any eye. Where the depth changes sharply along a segment they are not, so
  /// such a segment is halved first, and halved again.
  void appendProjected(Path out, PlaneView view) {
    final n = segments;
    var w0 = view.depth(xy[0], xy[1]);
    out.moveTo(view.x(xy[0], xy[1], w0), view.y(xy[0], xy[1], w0));
    for (var k = 0; k < n; k++) {
      final i = 6 * k;
      final x3 = xy[i + 6], y3 = xy[i + 7];
      final w3 = view.depth(x3, y3);
      if (straight[k] == 1) {
        if (isClosed && k == n - 1 && n > 1) break;
        out.lineTo(view.x(x3, y3, w3), view.y(x3, y3, w3));
      } else {
        _projectCubic(
          out,
          view,
          xy[i],
          xy[i + 1],
          w0,
          xy[i + 2],
          xy[i + 3],
          xy[i + 4],
          xy[i + 5],
          x3,
          y3,
          w3,
          0,
        );
      }
      w0 = w3;
    }
    if (isClosed) out.close();
  }

  static void _projectCubic(
    Path out,
    PlaneView view,
    double x0,
    double y0,
    double w0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
    double w3,
    int depth,
  ) {
    final w1 = view.depth(x1, y1), w2 = view.depth(x2, y2);
    final near = math.min(math.min(w0, w1), math.min(w2, w3));
    final far = math.max(math.max(w0, w1), math.max(w2, w3));
    if (far > near * 1.015 && depth < 5) {
      final ax = (x0 + x1) / 2, ay = (y0 + y1) / 2;
      final mx = (x1 + x2) / 2, my = (y1 + y2) / 2;
      final dx = (x2 + x3) / 2, dy = (y2 + y3) / 2;
      final bx = (ax + mx) / 2, by = (ay + my) / 2;
      final cx = (mx + dx) / 2, cy = (my + dy) / 2;
      final hx = (bx + cx) / 2, hy = (by + cy) / 2;
      final wh = view.depth(hx, hy);
      final d = depth + 1;
      _projectCubic(out, view, x0, y0, w0, ax, ay, bx, by, hx, hy, wh, d);
      _projectCubic(out, view, hx, hy, wh, cx, cy, dx, dy, x3, y3, w3, d);
      return;
    }
    final px = view.x(x0, y0, w0), py = view.y(x0, y0, w0);
    final qx = view.x(x3, y3, w3), qy = view.y(x3, y3, w3);
    final p = w1 / w0, q = w2 / w3;
    out.cubicTo(
      px + p * (view.x(x1, y1, w1) - px),
      py + p * (view.y(x1, y1, w1) - py),
      qx + q * (view.x(x2, y2, w2) - qx),
      qy + q * (view.y(x2, y2, w2) - qy),
      qx,
      qy,
    );
  }

  // ── cutting ───────────────────────────────────────────────────────────────

  /// Where [_cut] leaves its result. Painting is synchronous and single
  /// threaded, so one buffer serves every curve.
  static final Float64List _part = Float64List(8);
  static bool _partIsLine = false;

  /// Leaves the stretch of segment [k] between parameters [a] and [b] in
  /// [_part], by evaluating the cubic's blossom at the four corners.
  void _cut(int k, double a, double b) {
    final i = 6 * k;
    _partIsLine = straight[k] == 1;
    for (var axis = 0; axis < 2; axis++) {
      final p0 = xy[i + axis], p1 = xy[i + 2 + axis];
      final p2 = xy[i + 4 + axis], p3 = xy[i + 6 + axis];
      if (_partIsLine) {
        final from = p0 + (p3 - p0) * a, to = p0 + (p3 - p0) * b;
        _part[axis] = from;
        _part[2 + axis] = from + (to - from) / 3;
        _part[4 + axis] = from + (to - from) * 2 / 3;
        _part[6 + axis] = b == 1 ? p3 : to;
        continue;
      }
      final a01 = p0 + (p1 - p0) * a;
      final a12 = p1 + (p2 - p1) * a;
      final a23 = p2 + (p3 - p2) * a;
      final aa0 = a01 + (a12 - a01) * a;
      final aa1 = a12 + (a23 - a12) * a;
      final ab0 = a01 + (a12 - a01) * b;
      final ab1 = a12 + (a23 - a12) * b;
      final b01 = p0 + (p1 - p0) * b;
      final b12 = p1 + (p2 - p1) * b;
      final b23 = p2 + (p3 - p2) * b;
      final bb0 = b01 + (b12 - b01) * b;
      final bb1 = b12 + (b23 - b12) * b;
      _part[axis] = aa0 + (aa1 - aa0) * a;
      _part[2 + axis] = aa0 + (aa1 - aa0) * b;
      _part[4 + axis] = ab0 + (ab1 - ab0) * b;
      _part[6 + axis] = b == 1 ? p3 : bb0 + (bb1 - bb0) * b;
    }
  }

  /// This contour recut at the arc lengths [cuts], which must rise from 0 to
  /// [length] and include every one of [lengths]. Two contours recut at the
  /// same fractions have matching segments and can be blended handle by handle.
  Polybezier recutAt(Float64List cuts) {
    final n = cuts.length - 1;
    final out = Float64List(6 * n + 2);
    final flags = Uint8List(n);
    out[0] = xy[0];
    out[1] = xy[1];
    for (var j = 0; j < n; j++) {
      final k = _segmentAt((cuts[j] + cuts[j + 1]) / 2);
      _cut(
        k,
        _parameterAt(k, cuts[j] - lengths[k]),
        _parameterAt(k, cuts[j + 1] - lengths[k]),
      );
      for (var c = 2; c < 8; c++) {
        out[6 * j + c] = _part[c];
      }
      flags[j] = straight[k];
    }
    return Polybezier._(out, flags, isClosed);
  }

  /// The same contour travelled the other way.
  Polybezier reversed() {
    final n = xy.length ~/ 2, m = segments;
    final out = Float64List(xy.length);
    for (var i = 0; i < n; i++) {
      out[2 * i] = xy[2 * (n - 1 - i)];
      out[2 * i + 1] = xy[2 * (n - 1 - i) + 1];
    }
    final flags = Uint8List(m);
    for (var k = 0; k < m; k++) {
      flags[k] = straight[m - 1 - k];
    }
    return Polybezier._(out, flags, isClosed);
  }

  /// An open contour as the ring that goes along it and comes back the same way,
  /// round nothing.
  Polybezier get thereAndBack {
    final there = chain(<Polybezier>[this, reversed()]);
    return Polybezier._(there.xy, there.straight, true);
  }

  /// A closed contour made to start [s] along instead of where it did.
  Polybezier startingAt(double s) {
    assert(isClosed, 'only a closed contour can start anywhere');
    final total = length;
    s %= total;
    if (s < 1e-6 || total - s < 1e-6) return this;
    final b = PolybezierBuilder();
    final p = pointAt(s);
    b.moveTo(p.dx, p.dy);
    _copyRange(b, s, total);
    _copyRange(b, 0, s);
    b.close();
    final built = b.finish();
    return built.isEmpty ? this : built.first;
  }

  /// The stretch between arc lengths [from] and [to] as a contour of its own.
  Polybezier stretch(double from, double to) {
    final b = PolybezierBuilder();
    final p = pointAt(from);
    b.moveTo(p.dx, p.dy);
    _copyRange(b, from, to);
    final built = b.finish();
    return built.isEmpty ? Polybezier.through(<Offset>[p]) : built.first;
  }

  void _copyRange(PolybezierBuilder b, double from, double to) {
    final last = _segmentAt(to);
    for (var k = _segmentAt(from); k <= last; k++) {
      final a = _parameterAt(k, from - lengths[k]);
      final z = _parameterAt(k, to - lengths[k]);
      if (z - a < 1e-6) continue;
      _cut(k, a, z);
      if (_partIsLine) {
        b.lineTo(_part[6], _part[7]);
      } else {
        b.cubicTo(_part[2], _part[3], _part[4], _part[5], _part[6], _part[7]);
      }
    }
  }

  /// Several contours joined end to end into one open one. Each must start
  /// where the one before it stops.
  static Polybezier chain(List<Polybezier> parts) {
    var n = 0;
    for (final p in parts) {
      n += p.segments;
    }
    final out = Float64List(6 * n + 2);
    final flags = Uint8List(n);
    out[0] = parts.first.xy[0];
    out[1] = parts.first.xy[1];
    var at = 0;
    for (final p in parts) {
      out.setRange(6 * at + 2, 6 * (at + p.segments) + 2, p.xy, 2);
      flags.setRange(at, at + p.segments, p.straight);
      at += p.segments;
    }
    return Polybezier._(out, flags, false);
  }

  /// Whether it turns on the spot anywhere but at its ends.
  late final bool hasCorners = () {
    for (var k = isClosed ? 0 : 1; k < segments; k++) {
      final before = k == 0 ? segments - 1 : k - 1;
      final (ax, ay) = _heading(before, atEnd: true);
      final (bx, by) = _heading(k, atEnd: false);
      final a = ax * ax + ay * ay, b = bx * bx + by * by;
      // Ten degrees.
      if (ax * bx + ay * by < 0.985 * math.sqrt(a * b)) return true;
    }
    return false;
  }();

  /// Which way segment [k] sets off, or arrives.
  (double, double) _heading(int k, {required bool atEnd}) {
    // A handle may sit on its own end point. The next one along gives the way.
    for (var i = 1; i < 3; i++) {
      final from = 6 * k + (atEnd ? 6 - 2 * i : 0);
      final to = 6 * k + (atEnd ? 6 : 2 * i);
      final dx = xy[to] - xy[from], dy = xy[to + 1] - xy[from + 1];
      if (dx * dx + dy * dy > 1e-9) return (dx, dy);
    }
    final i = 6 * k;
    return (xy[i + 6] - xy[i], xy[i + 7] - xy[i + 1]);
  }

  /// Twice the area enclosed, positive when the contour runs clockwise on
  /// screen (y down). An open contour counts as closed by a straight edge.
  late final double doubleArea = () {
    var sum = 0.0;
    for (var k = 0; k < segments; k++) {
      final i = 6 * k;
      final x0 = xy[i], y0 = xy[i + 1], x3 = xy[i + 6], y3 = xy[i + 7];
      if (straight[k] == 1) {
        sum += x0 * y3 - x3 * y0;
        continue;
      }
      final x1 = xy[i + 2], y1 = xy[i + 3], x2 = xy[i + 4], y2 = xy[i + 5];
      // Green's theorem on a cubic, in closed form.
      sum +=
          0.6 * (x0 * y1 - x1 * y0) +
          0.3 * (x0 * y2 - x2 * y0) +
          0.1 * (x0 * y3 - x3 * y0) +
          0.3 * (x1 * y2 - x2 * y1) +
          0.3 * (x1 * y3 - x3 * y1) +
          0.6 * (x2 * y3 - x3 * y2);
    }
    final n = xy.length;
    return sum + xy[n - 2] * xy[1] - xy[0] * xy[n - 1];
  }();

  /// Whether ([px], [py]) lies inside the contour, closed if need be.
  bool encloses(double px, double py) => windingAt(px, py).isOdd;

  /// How many times the contour, closed if need be, goes round ([px], [py]):
  /// clockwise on screen less the other way. Counts crossings against each segment
  /// split into four chords, which is ample for telling a hole from an island.
  int windingAt(double px, double py) {
    final box = bounds;
    return px < box.left || px > box.right || py < box.top || py > box.bottom
        ? 0
        : windingOf(xy, straight, px, py);
  }

  /// The same of a contour of which there is no more than its [xy], and which of
  /// its segments are [straight].
  static int windingOf(
    Float64List xy,
    Uint8List straight,
    double px,
    double py,
  ) {
    var winding = 0;
    var x0 = xy[0], y0 = xy[1];
    void edge(double x, double y) {
      if ((y0 > py) != (y > py) && px < (x - x0) * (py - y0) / (y - y0) + x0) {
        winding += y > y0 ? 1 : -1;
      }
      x0 = x;
      y0 = y;
    }

    for (var k = 0; k < straight.length; k++) {
      final i = 6 * k;
      if (straight[k] == 0) {
        for (var j = 1; j < 4; j++) {
          final t = j / 4, u = 1 - t;
          final a = u * u * u, b = 3 * u * u * t;
          final c = 3 * u * t * t, d = t * t * t;
          edge(
            a * xy[i] + b * xy[i + 2] + c * xy[i + 4] + d * xy[i + 6],
            a * xy[i + 1] + b * xy[i + 3] + c * xy[i + 5] + d * xy[i + 7],
          );
        }
      }
      edge(xy[i + 6], xy[i + 7]);
    }
    edge(xy[0], xy[1]);
    return winding;
  }
}

/// Collects drawing commands into [Polybezier]s, one per subpath, optionally
/// carrying each point through a transform on the way in.
final class PolybezierBuilder extends SvgPathSink {
  PolybezierBuilder({
    SvgTransform? transform,
    this.keepDots = true,
    this.closeAll = false,
    this.closeTouching = false,
  }) : _transform =
           transform == null || transform.isIdentity ? null : transform;

  /// Length given to a zero-length subpath so its round caps have something to
  /// sit on. SVG draws `M12 17h0` as a dot, and so does this.
  static const double dotLength = 0.01;

  /// Whether a subpath that never went anywhere becomes a dot, rather than
  /// nothing.
  final bool keepDots;

  /// Whether every subpath is closed, as filling one does.
  final bool closeAll;

  /// Whether a subpath that ends where it began is closed. Optimizers drop the
  /// `z` of a round-capped ring because it looks the same without, but it is a
  /// ring all the same.
  final bool closeTouching;

  final SvgTransform? _transform;
  final List<Polybezier> _done = <Polybezier>[];

  Float64List _xy = Float64List(128);
  Uint8List _straight = Uint8List(24);
  int _count = 0;
  bool _open = false; // a subpath has begun
  bool _drew = false; // …and something was drawn in it, however short

  double _startX = 0, _startY = 0;
  double _x = 0, _y = 0;

  /// Everything collected.
  List<Polybezier> finish() {
    _flush(closed: false);
    return _done;
  }

  double _tx(double x, double y) {
    final m = _transform;
    return m == null ? x : m.a * x + m.c * y + m.e;
  }

  double _ty(double x, double y) {
    final m = _transform;
    return m == null ? y : m.b * x + m.d * y + m.f;
  }

  @override
  void moveTo(double x, double y) {
    _flush(closed: false);
    _begin(_tx(x, y), _ty(x, y));
  }

  void _begin(double x, double y) {
    _startX = _x = _xy[0] = x;
    _startY = _y = _xy[1] = y;
    _open = true;
    _drew = false;
  }

  @override
  void lineTo(double x, double y) => _line(_tx(x, y), _ty(x, y));

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => _cubic(
    _tx(x1, y1),
    _ty(x1, y1),
    _tx(x2, y2),
    _ty(x2, y2),
    _tx(x3, y3),
    _ty(x3, y3),
  );

  @override
  void close() {
    if (!_open) return;
    _drew = true;
    _flush(closed: true);
  }

  /// Drawing on after a close starts a new subpath where the last one began.
  void _ensureOpen() {
    if (!_open) _begin(_startX, _startY);
    _drew = true;
  }

  void _line(double x, double y) {
    _ensureOpen();
    if (x == _x && y == _y) return;
    _pushLine(x, y);
  }

  /// Handles go at the thirds, so a line blends with a curve segment for
  /// segment without a special case.
  void _pushLine(double x, double y) {
    final dx = (x - _x) / 3, dy = (y - _y) / 3;
    _push(_x + dx, _y + dy, x - dx, y - dy, x, y, 1);
  }

  void _cubic(double x1, double y1, double x2, double y2, double x, double y) {
    _ensureOpen();
    // Design tools export many a straight edge as a cubic. Handles that lie on
    // the chord, between its ends, make it a line in all but name.
    final dx = x - _x, dy = y - _y;
    final d2 = dx * dx + dy * dy;
    if (d2 > 0) {
      final ax = x1 - _x, ay = y1 - _y, bx = x2 - _x, by = y2 - _y;
      final slack = 1e-6 * d2;
      final pa = ax * dx + ay * dy, pb = bx * dx + by * dy;
      if ((ax * dy - ay * dx).abs() <= slack &&
          (bx * dy - by * dx).abs() <= slack &&
          pa >= 0 &&
          pb >= 0 &&
          pa <= d2 &&
          pb <= d2) {
        return _line(x, y);
      }
    } else if (x1 == _x && y1 == _y && x2 == _x && y2 == _y) {
      return; // went nowhere
    }
    _pushCubic(x1, y1, x2, y2, x, y, 0);
  }

  /// Adds a cubic, halving one that turns too sharply to be measured well.
  ///
  /// Everything downstream leans on arc length, and a fixed quadrature only
  /// gets that right on a curve whose speed varies gently. Arcs and soft
  /// corners always do. A loop or a near-cusp is cut until its halves do too,
  /// which changes nothing about its shape.
  void _pushCubic(
    double x1,
    double y1,
    double x2,
    double y2,
    double x,
    double y,
    int depth,
  ) {
    final x0 = _x, y0 = _y;
    if (depth < 8 && !_isGentle(x0, y0, x1, y1, x2, y2, x, y)) {
      final ax = (x0 + x1) / 2, ay = (y0 + y1) / 2;
      final mx = (x1 + x2) / 2, my = (y1 + y2) / 2;
      final dx = (x2 + x) / 2, dy = (y2 + y) / 2;
      final bx = (ax + mx) / 2, by = (ay + my) / 2;
      final cx = (mx + dx) / 2, cy = (my + dy) / 2;
      final hx = (bx + cx) / 2, hy = (by + cy) / 2;
      final whole = Polybezier._cubicLength(x0, y0, x1, y1, x2, y2, x, y);
      final halves =
          Polybezier._cubicLength(x0, y0, ax, ay, bx, by, hx, hy) +
          Polybezier._cubicLength(hx, hy, cx, cy, dx, dy, x, y);
      if ((whole - halves).abs() > 1e-4) {
        _pushCubic(ax, ay, bx, by, hx, hy, depth + 1);
        _pushCubic(cx, cy, dx, dy, x, y, depth + 1);
        return;
      }
    }
    _push(x1, y1, x2, y2, x, y, 0);
  }

  /// Whether the three legs of the control polygon all head much the same way
  /// at much the same pace: true of nearly every curve in a real icon, and
  /// enough to know the quadrature is exact without checking.
  static bool _isGentle(
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    final ax = x1 - x0, ay = y1 - y0;
    final bx = x2 - x1, by = y2 - y1;
    final cx = x3 - x2, cy = y3 - y2;
    final a = ax * ax + ay * ay, b = bx * bx + by * by, c = cx * cx + cy * cy;
    final most = math.max(a, math.max(b, c));
    final least = math.min(a, math.min(b, c));
    return least * 25 > most &&
        ax * bx + ay * by > 0 &&
        bx * cx + by * cy > 0 &&
        ax * cx + ay * cy > -0.2 * most;
  }

  void _push(
    double x1,
    double y1,
    double x2,
    double y2,
    double x,
    double y,
    int line,
  ) {
    final i = 6 * _count + 2;
    if (i + 6 > _xy.length) {
      _xy = Float64List(_xy.length * 2)..setAll(0, _xy);
    }
    if (_count >= _straight.length) {
      _straight = Uint8List(_straight.length * 2)..setAll(0, _straight);
    }
    _xy[i] = x1;
    _xy[i + 1] = y1;
    _xy[i + 2] = x2;
    _xy[i + 3] = y2;
    _xy[i + 4] = _x = x;
    _xy[i + 5] = _y = y;
    _straight[_count++] = line;
  }

  void _flush({required bool closed}) {
    if (!_open) return;
    _open = false;
    if (_count == 0) {
      if (!_drew || !keepDots) return;
      _xy[0] = _startX;
      _xy[1] = _startY;
      _pushLine(_startX + dotLength, _startY);
      closed = false;
    } else {
      // A gap this small is rounding. The end moves onto the start, rather than
      // being bridged to it by a sliver of an edge.
      final gap = math.max((_x - _startX).abs(), (_y - _startY).abs());
      final touching = gap < 1e-3 && _count > 1;
      closed = closed || closeAll || (closeTouching && touching);
      if (closed && touching) {
        _xy[6 * _count] = _startX;
        _xy[6 * _count + 1] = _startY;
      } else if (closed && gap > 0) {
        _pushLine(_startX, _startY);
      }
    }
    _done.add(
      Polybezier._(
        Float64List(6 * _count + 2)..setRange(0, 6 * _count + 2, _xy),
        Uint8List(_count)..setRange(0, _count, _straight),
        closed,
      ),
    );
    _count = 0;
  }
}
