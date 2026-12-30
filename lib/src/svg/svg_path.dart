// Reads SVG path data, the value of a `<path d="…">` attribute, and replays it
// as absolute moveTo / lineTo / cubicTo / close calls.
//
// One pass over the string with the whole state in a handful of doubles: no
// tokens, no segment objects, no matrices, nothing allocated per command.
//
// Lineage: the grammar and the arc normalization follow Dan Field's
// `path_parsing` (MIT, © 2018, full text in THIRD_PARTY_NOTICES.md), itself a
// port of Chromium's SVG path parser. The implementation is this package's own.

import 'dart:math' as math;

/// Parses [d], the value of an SVG `<path d="…">` attribute, and drives [sink]
/// with the drawing commands it describes.
///
/// Relative coordinates, smooth and quadratic curves, and elliptical arcs are
/// all resolved down to absolute moveTo / lineTo / cubicTo / close. A null or
/// empty [d] emits nothing.
///
/// Throws a [FormatException] carrying the offending offset when the data is
/// malformed. As the SVG specification asks, every segment before the error has
/// already reached [sink] by then, so a caller that catches it can keep the
/// part that was valid.
void parseSvgPathData(String? d, SvgPathSink sink) {
  if (d == null || d.isEmpty) return;
  _PathReader(d, sink).read();
}

/// Receiver for the normalized output of [parseSvgPathData]. Only these four
/// commands are ever emitted; arcs and quadratics arrive as cubics.
abstract class SvgPathSink {
  /// Lets subclasses be const.
  const SvgPathSink();

  /// Starts a new subpath at ([x], [y]).
  void moveTo(double x, double y);

  /// Draws a straight line to ([x], [y]).
  void lineTo(double x, double y);

  /// Draws a cubic Bézier to ([x3], [y3]) with handles ([x1], [y1]) and
  /// ([x2], [y2]).
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  );

  /// Closes the current subpath back to where it started.
  void close();
}

// Command letters, lower-cased: absolute and relative share a case and differ
// only in the origin their operands are measured from.
const int _a = 0x61;
const int _c = 0x63;
const int _h = 0x68;
const int _l = 0x6C;
const int _m = 0x6D;
const int _q = 0x71;
const int _s = 0x73;
const int _t = 0x74;
const int _v = 0x76;
const int _z = 0x7A;

const int _zero = 0x30;
const int _nine = 0x39;
const int _plus = 0x2B;
const int _comma = 0x2C;
const int _minus = 0x2D;
const int _dot = 0x2E;
const int _e = 0x65;

/// Exactly representable powers of ten. Dividing an integer mantissa by one of
/// these rounds once, so `0.1` parses to the same double a Dart literal does.
const List<double> _pow10 = <double>[
  1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, //
  1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22,
];

final class _PathReader {
  _PathReader(this._d, this._sink) : _end = _d.length;

  final String _d;
  final SvgPathSink _sink;
  final int _end;

  int _i = 0;

  // The current point, the start of the current subpath, and the last control
  // point (which a smooth curve reflects).
  double _x = 0, _y = 0;
  double _startX = 0, _startY = 0;
  double _ctrlX = 0, _ctrlY = 0;

  void read() {
    _skipSpace();
    var command = 0; // lower-case letter in force; 0 until the first moveto
    var relative = false;
    var previousCurve = 0; // _c after a cubic, _q after a quadratic, else 0

    while (_i < _end) {
      final unit = _d.codeUnitAt(_i);
      if (_startsNumber(unit)) {
        // Operands with no letter repeat the last command, except that a moveto
        // repeats as a lineto and a closepath takes no operands at all.
        if (command == 0 || command == _z) throw _error('Expected a command');
        if (command == _m) command = _l;
      } else {
        final letter = unit | 0x20;
        if (command == 0 && letter != _m) {
          throw _error('Path data must begin with a moveto');
        }
        command = letter;
        relative = unit >= _a;
        _i++;
        _skipSpace();
      }

      final ox = relative ? _x : 0.0;
      final oy = relative ? _y : 0.0;
      var curve = 0;

      switch (command) {
        case _m:
          final x = ox + _number(), y = oy + _number();
          _sink.moveTo(x, y);
          _startX = _x = x;
          _startY = _y = y;

        case _l:
          _lineTo(ox + _number(), oy + _number());

        case _h:
          _lineTo(ox + _number(), _y);

        case _v:
          _lineTo(_x, oy + _number());

        case _c:
          curve = _c;
          final x1 = ox + _number(), y1 = oy + _number();
          final x2 = ox + _number(), y2 = oy + _number();
          _cubicTo(x1, y1, x2, y2, ox + _number(), oy + _number());

        case _s:
          curve = _c;
          final smooth = previousCurve == _c;
          final x1 = smooth ? 2 * _x - _ctrlX : _x;
          final y1 = smooth ? 2 * _y - _ctrlY : _y;
          final x2 = ox + _number(), y2 = oy + _number();
          _cubicTo(x1, y1, x2, y2, ox + _number(), oy + _number());

        case _q:
          curve = _q;
          final cx = ox + _number(), cy = oy + _number();
          _quadTo(cx, cy, ox + _number(), oy + _number());

        case _t:
          curve = _q;
          final smooth = previousCurve == _q;
          final cx = smooth ? 2 * _x - _ctrlX : _x;
          final cy = smooth ? 2 * _y - _ctrlY : _y;
          _quadTo(cx, cy, ox + _number(), oy + _number());

        case _a:
          final rx = _number(), ry = _number(), rotation = _number();
          final large = _flag(), sweep = _flag();
          final x = ox + _number(), y = oy + _number();
          _arcTo(rx.abs(), ry.abs(), rotation, large, sweep, x, y);

        case _z:
          _sink.close();
          _x = _startX;
          _y = _startY;

        default:
          _i--; // the unknown letter was already stepped over
          throw _error('Unknown path command');
      }
      previousCurve = curve;
    }
  }

  void _lineTo(double x, double y) {
    _sink.lineTo(x, y);
    _x = x;
    _y = y;
  }

  void _cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x,
    double y,
  ) {
    _sink.cubicTo(x1, y1, x2, y2, x, y);
    _ctrlX = x2;
    _ctrlY = y2;
    _x = x;
    _y = y;
  }

  /// Raises a quadratic to the cubic that traces it exactly: each handle sits
  /// two thirds of the way from its end point to the quadratic's control.
  void _quadTo(double cx, double cy, double x, double y) {
    _sink.cubicTo(
      (_x + 2 * cx) / 3,
      (_y + 2 * cy) / 3,
      (x + 2 * cx) / 3,
      (y + 2 * cy) / 3,
      x,
      y,
    );
    _ctrlX = cx;
    _ctrlY = cy;
    _x = x;
    _y = y;
  }

  /// Splits an elliptical arc into cubics of at most a quarter turn each,
  /// following the endpoint-to-center conversion in the SVG implementation
  /// notes. A zero radius or coincident ends degenerate to a line.
  void _arcTo(
    double rx,
    double ry,
    double rotation,
    bool large,
    bool sweep,
    double x,
    double y,
  ) {
    if (rx == 0 || ry == 0 || (x == _x && y == _y)) return _lineTo(x, y);

    final phi = rotation * math.pi / 180;
    final cosPhi = math.cos(phi), sinPhi = math.sin(phi);

    // Radii too small to span the end points are scaled up until they just do.
    final hx = (_x - x) / 2, hy = (_y - y) / 2;
    final mx = (cosPhi * hx + sinPhi * hy) / rx;
    final my = (cosPhi * hy - sinPhi * hx) / ry;
    final stretch = mx * mx + my * my;
    if (stretch > 1) {
      final k = math.sqrt(stretch);
      rx *= k;
      ry *= k;
    }

    // Both ends in the space where the ellipse is a unit circle.
    final ux0 = (cosPhi * _x + sinPhi * _y) / rx;
    final uy0 = (cosPhi * _y - sinPhi * _x) / ry;
    final ux1 = (cosPhi * x + sinPhi * y) / rx;
    final uy1 = (cosPhi * y - sinPhi * x) / ry;
    final dx = ux1 - ux0, dy = uy1 - uy0;
    var offset = math.sqrt(math.max(1 / (dx * dx + dy * dy) - 0.25, 0));
    if (!offset.isFinite) offset = 0; // ends closer than a double can square
    if (large == sweep) offset = -offset;
    final cx = (ux0 + ux1) / 2 - dy * offset;
    final cy = (uy0 + uy1) / 2 + dx * offset;

    final theta = math.atan2(uy0 - cy, ux0 - cx);
    var delta = math.atan2(uy1 - cy, ux1 - cx) - theta;
    if (delta < 0 && sweep) {
      delta += 2 * math.pi;
    } else if (delta > 0 && !sweep) {
      delta -= 2 * math.pi;
    }

    if (!delta.isFinite) throw _error('Number out of range');

    // The nudge keeps a mathematically exact quarter turn from rounding up into
    // two segments.
    final pieces = (delta / (math.pi / 2 + 0.001)).abs().ceil();
    if (pieces == 0) return _lineTo(x, y);
    final step = delta / pieces;
    final handle = 4 / 3 * math.tan(step / 4);

    // Unit circle back to the page.
    final ax = cosPhi * rx, bx = -sinPhi * ry;
    final ay = sinPhi * rx, by = cosPhi * ry;

    var cosA = math.cos(theta), sinA = math.sin(theta);
    for (var i = 1; i <= pieces; i++) {
      final angle = theta + step * i;
      final cosB = math.cos(angle), sinB = math.sin(angle);
      final u1 = cx + cosA - handle * sinA, v1 = cy + sinA + handle * cosA;
      final u2 = cx + cosB + handle * sinB, v2 = cy + sinB - handle * cosB;
      final u3 = cx + cosB, v3 = cy + sinB;
      // The last piece lands on the authored end point itself, so rounding can
      // never open a hairline gap in a closed shape.
      final last = i == pieces;
      _sink.cubicTo(
        ax * u1 + bx * v1,
        ay * u1 + by * v1,
        ax * u2 + bx * v2,
        ay * u2 + by * v2,
        last ? x : ax * u3 + bx * v3,
        last ? y : ay * u3 + by * v3,
      );
      cosA = cosB;
      sinA = sinB;
    }
    _x = x;
    _y = y;
  }

  // ── lexing ────────────────────────────────────────────────────────────────

  static bool _startsNumber(int unit) =>
      (unit >= _zero && unit <= _nine) ||
      unit == _minus ||
      unit == _dot ||
      unit == _plus;

  /// Reads one number and the separator after it.
  double _number() {
    final d = _d, end = _end;
    var i = _i;
    var unit = i < end ? d.codeUnitAt(i) : -1;

    final negative = unit == _minus;
    if (negative || unit == _plus) {
      unit = ++i < end ? d.codeUnitAt(i) : -1;
    }

    // Every digit goes into one mantissa, and the decimal point only moves the
    // power of ten it is scaled by afterwards.
    var mantissa = 0.0;
    var digits = 0;
    var power = 0;
    while (unit >= _zero && unit <= _nine) {
      mantissa = mantissa * 10 + (unit - _zero);
      digits++;
      unit = ++i < end ? d.codeUnitAt(i) : -1;
    }
    if (unit == _dot) {
      unit = ++i < end ? d.codeUnitAt(i) : -1;
      while (unit >= _zero && unit <= _nine) {
        mantissa = mantissa * 10 + (unit - _zero);
        digits++;
        power--;
        unit = ++i < end ? d.codeUnitAt(i) : -1;
      }
    }
    if (digits == 0) throw _error('Expected a number');

    if (unit != -1 && unit | 0x20 == _e) {
      var j = i + 1;
      final sign = j < end ? d.codeUnitAt(j) : -1;
      if (sign == _minus || sign == _plus) j++;
      var exponent = 0;
      final first = j;
      while (j < end) {
        final digit = d.codeUnitAt(j) - _zero;
        if (digit < 0 || digit > 9) break;
        if (exponent < 9999) exponent = exponent * 10 + digit;
        j++;
      }
      if (j == first) throw _error('Expected an exponent');
      power += sign == _minus ? -exponent : exponent;
      i = j;
    }

    final double value;
    if (power == 0 || mantissa == 0) {
      value = mantissa;
    } else if (power < 0) {
      value =
          power >= -22
              ? mantissa / _pow10[-power]
              : mantissa * math.pow(10.0, power);
    } else {
      value = mantissa * (power <= 22 ? _pow10[power] : math.pow(10.0, power));
    }
    if (!value.isFinite) throw _error('Number out of range');

    _i = i;
    _skipSeparator();
    return negative ? -value : value;
  }

  /// Reads an arc flag: a single `0` or `1`, which may run straight into the
  /// next operand (`a1 1 0 01.5.5`).
  bool _flag() {
    final unit = _i < _end ? _d.codeUnitAt(_i) : -1;
    if (unit != _zero && unit != _zero + 1) {
      throw _error('Expected an arc flag (0 or 1)');
    }
    _i++;
    _skipSeparator();
    return unit != _zero;
  }

  void _skipSpace() {
    while (_i < _end) {
      final unit = _d.codeUnitAt(_i);
      // Space, tab, line feed, form feed, carriage return.
      if (unit != 0x20 && (unit < 0x09 || unit > 0x0D || unit == 0x0B)) return;
      _i++;
    }
  }

  void _skipSeparator() {
    _skipSpace();
    if (_i < _end && _d.codeUnitAt(_i) == _comma) {
      _i++;
      _skipSpace();
    }
  }

  FormatException _error(String message) => FormatException(
    'Invalid SVG path data: ${message[0].toLowerCase()}${message.substring(1)}',
    _d,
    _i,
  );
}
