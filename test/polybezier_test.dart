import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/src/polybezier.dart';
import 'package:iconic_morph/src/projection_3d.dart';
import 'package:iconic_morph/src/svg/svg_path.dart';

/// The curve core against an independent oracle: the engine's own path
/// measurement, taken at a thousand times the size because it flattens curves
/// to within half a unit.
const double _zoom = 1000;

List<Polybezier> _curves(
  String d, {
  bool closeAll = false,
  bool closeTouching = false,
}) {
  final b = PolybezierBuilder(closeAll: closeAll, closeTouching: closeTouching);
  parseSvgPathData(d, b);
  return b.finish();
}

Path _zoomed(Polybezier c) => c.path.transform(
  Float64List.fromList([
    _zoom, 0, 0, 0, 0, _zoom, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, //
  ]),
);

/// A random contour on a 24-unit box, of the lines and curves icons are made of.
String _randomPath(math.Random r) {
  double at() => r.nextDouble() * 24;
  final out = StringBuffer('M${at()} ${at()}');
  for (var i = 0, n = 1 + r.nextInt(6); i < n; i++) {
    switch (r.nextInt(3)) {
      case 0:
        out.write('L${at()} ${at()}');
      case 1:
        out.write('C${at()} ${at()} ${at()} ${at()} ${at()} ${at()}');
      case 2:
        final radius = 1 + r.nextDouble() * 6;
        out.write(
          'A$radius $radius ${r.nextInt(360)} '
          '${r.nextInt(2)} ${r.nextInt(2)} ${at()} ${at()}',
        );
    }
  }
  if (r.nextBool()) out.write('Z');
  return out.toString();
}

void main() {
  group('against the engine\'s own measurement', () {
    final random = math.Random(7);
    final contours = [
      for (var i = 0; i < 400; i++) ..._curves(_randomPath(random)),
    ];

    test('length', () {
      for (final c in contours) {
        final metric = _zoomed(c).computeMetrics().single;
        expect(c.length, closeTo(metric.length / _zoom, 1e-2));
      }
    });

    test('point and direction at any distance', () {
      for (final c in contours) {
        final metric = _zoomed(c).computeMetrics().single;
        for (final f in const [0.0, 0.13, 0.37, 0.5, 0.81, 1.0]) {
          final ours = c.pointAt(c.length * f);
          final theirs = metric.getTangentForOffset(metric.length * f)!;
          expect(
            (ours - theirs.position / _zoom).distance,
            lessThan(0.02),
            reason: 'at $f of ${c.length}',
          );
        }
      }
    });

    test('bounds are tight', () {
      for (final c in contours) {
        final metric = _zoomed(c).computeMetrics().single;
        var sampled = Rect.fromLTWH(c.xy[0], c.xy[1], 0, 0);
        for (var i = 0; i <= 2000; i++) {
          final p = metric.getTangentForOffset(metric.length * i / 2000)!;
          final q = p.position / _zoom;
          sampled = sampled.expandToInclude(Rect.fromLTWH(q.dx, q.dy, 0, 0));
        }
        expect(c.bounds.inflate(1e-3).contains(sampled.topLeft), isTrue);
        expect(c.bounds.left, closeTo(sampled.left, 0.1));
        expect(c.bounds.top, closeTo(sampled.top, 0.1));
        expect(c.bounds.right, closeTo(sampled.right, 0.1));
        expect(c.bounds.bottom, closeTo(sampled.bottom, 0.1));
      }
    });
  });

  group('cutting', () {
    final random = math.Random(11);

    test('a stretch starts, ends and measures what was asked for', () {
      for (var i = 0; i < 300; i++) {
        final c = _curves(_randomPath(random)).first;
        final a = c.length * random.nextDouble() * 0.6;
        final b = a + (c.length - a) * (0.1 + 0.8 * random.nextDouble());
        final out = _CapturedPath();
        final path = Path();
        expect(c.appendRange(path, a, b), isTrue);
        final piece = path.transform(out.zoom).computeMetrics().single;
        expect(piece.length / _zoom, closeTo(b - a, 1e-2));
        final from = piece.getTangentForOffset(0)!.position / _zoom;
        final to = piece.getTangentForOffset(piece.length)!.position / _zoom;
        expect((from - c.pointAt(a)).distance, lessThan(1e-3));
        expect((to - c.pointAt(b)).distance, lessThan(1e-3));
      }
    });

    test('the whole of a closed contour closes, a part of it does not', () {
      final c = _curves('M4 4H20V20H4Z').single;
      expect(c.isClosed, isTrue);
      final whole = Path(), part = Path();
      c.appendRange(whole, 0, c.length);
      c.appendRange(part, 0, c.length * 0.9);
      expect(whole.computeMetrics().single.isClosed, isTrue);
      expect(part.computeMetrics().single.isClosed, isFalse);
    });

    test('an empty or inverted stretch adds nothing', () {
      final c = _curves('M4 12H20').single;
      expect(c.appendRange(Path(), 5, 5), isFalse);
      expect(c.appendRange(Path(), 9, 2), isFalse);
      expect(c.appendRange(Path(), 40, 50), isFalse);
      expect(c.appendRange(Path(), double.nan, 5), isFalse);
    });

    test('corners survive exactly, wherever the cut falls', () {
      // A flattened copy sampled every 0.6 units used to shave these off.
      final c = _curves('M4 4L20 4L20 20').single;
      final path = Path();
      c.appendRange(path, 3.1, 29.7);
      expect(path.getBounds().right, 20);
      expect(path.getBounds().top, 4);
    });

    test('a rough sample is where it says, whatever the pace of the curve', () {
      // The handles of this one crowd one end of it.
      final lid = _curves('M3 12C3 11 11 -9 21 12M2 2C2 2 3 2 22 20').toList();
      final r = math.Random(4);
      for (final c in [
        ...lid,
        for (var i = 0; i < 200; i++) ..._curves(_randomPath(r)),
      ]) {
        final rough = c.roughSample(49), exact = c.sample(49);
        for (var i = 0; i < rough.length; i++) {
          expect(rough[i], closeTo(exact[i], 0.02 * c.length), reason: '$i');
        }
      }
      for (final c in lid) {
        final rough = c.roughSample(49), exact = c.sample(49);
        for (var i = 0; i < rough.length; i++) {
          expect(rough[i], closeTo(exact[i], 0.15), reason: '$i');
        }
      }
    });

    test('a stretch is that part of the curve, and measures so', () {
      final r = math.Random(5);
      for (var n = 0; n < 200; n++) {
        for (final c in _curves(_randomPath(r))) {
          final a = c.length * r.nextDouble() * 0.5;
          final b = a + (c.length - a) * r.nextDouble();
          final part = c.stretch(a, b);
          expect(part.isClosed, isFalse);
          expect(part.length, closeTo(b - a, 1e-3));
          for (final at in const [0.0, 0.3, 0.8, 1.0]) {
            final p = part.pointAt(part.length * at);
            final q = c.pointAt(a + (b - a) * at);
            expect((p - q).distance, lessThan(1e-3));
          }
        }
      }
      final line = _curves('M2 2h20v20').single;
      expect(line.stretch(20, 30).segments, 1, reason: 'from corner to corner');
      expect(line.stretch(5, 5).length, 0);
    });

    test('recutting changes the segments and nothing else', () {
      for (var i = 0; i < 100; i++) {
        final c = _curves(_randomPath(random)).first;
        final cuts =
            <double>{
                ...c.lengths,
                for (var j = 0; j < 5; j++) c.length * random.nextDouble(),
              }.toList()
              ..sort();
        final d = c.recutAt(Float64List.fromList(cuts));
        expect(d.segments, cuts.length - 1);
        expect(d.length, closeTo(c.length, 1e-3));
        for (var j = 0; j <= 10; j++) {
          final s = c.length * j / 10;
          expect((c.pointAt(s) - d.pointAt(s)).distance, lessThan(5e-3));
        }
      }
    });

    test('reversing twice is the identity, once is the other way round', () {
      final c = _curves('M3 5C8 1 16 9 21 5L12 20').single;
      final r = c.reversed();
      expect(r.reversed().xy, c.xy);
      expect((r.pointAt(4) - c.pointAt(c.length - 4)).distance, lessThan(1e-4));
    });

    test('a ring can start anywhere without changing shape', () {
      final c = _curves('M12 3A9 9 0 1 1 11.99 3Z').single;
      final moved = c.startingAt(c.length / 3);
      expect(moved.isClosed, isTrue);
      expect(moved.length, closeTo(c.length, 1e-3));
      expect(
        (moved.pointAt(0) - c.pointAt(c.length / 3)).distance,
        lessThan(1e-4),
      );
      expect(moved.bounds.center.dx, closeTo(c.bounds.center.dx, 1e-3));
    });

    test('chaining joins contours end to end', () {
      final a = _curves('M0 0H10').single;
      final b = _curves('M10 0C10 5 15 5 15 10').single;
      final c = Polybezier.chain([a, b]);
      expect(c.length, closeTo(a.length + b.length, 1e-9));
      expect(c.pointAt(a.length), const Offset(10, 0));
    });
  });

  group('area and containment', () {
    test('signed area follows the direction of travel', () {
      final cw = _curves('M4 4H20V20H4Z').single;
      expect(cw.doubleArea, closeTo(2 * 256, 1e-9));
      expect(cw.reversed().doubleArea, closeTo(-2 * 256, 1e-9));
      final circle = _curves('M20 12A8 8 0 1 1 4 12A8 8 0 1 1 20 12Z').single;
      expect(circle.doubleArea.abs() / 2, closeTo(math.pi * 64, 0.1));
    });

    test('knows how often it goes round a point, and which way', () {
      final once = _curves('M4 4h16v16H4Z').single;
      expect(once.windingAt(12, 12), 1);
      expect(once.windingAt(2, 12), 0);
      expect(once.reversed().windingAt(12, 12), -1);
      final twice = _curves('M4 4h16v16H4V4h16v16H4Z').single;
      expect((twice.windingAt(12, 12), twice.encloses(12, 12)), (2, false));
      final eight = _curves('M4 4L20 20H4L20 4Z').single;
      expect(eight.windingAt(12, 6) * eight.windingAt(12, 18), -1);
    });

    test('encloses tells inside from outside, and from a hole\'s own hole', () {
      final ring = _curves('M12 2A10 10 0 1 1 11.99 2Z').single;
      expect(ring.encloses(12, 12), isTrue);
      expect(ring.encloses(12, 21.5), isTrue);
      expect(ring.encloses(3, 3), isFalse);
      expect(ring.encloses(-5, 12), isFalse);
    });
  });

  group('degenerate geometry', () {
    test('a zero-length line is a dot, a bare moveto is nothing', () {
      final dot = closeTo(PolybezierBuilder.dotLength, 1e-9);
      expect(_curves('M12 12h0').single.length, dot);
      expect(_curves('M12 12z').single.length, dot);
      expect(_curves('M12 12'), isEmpty);
      expect(_curves('M12 12M4 4H8'), hasLength(1));
    });

    test('a ring without its z is a ring when asked, for every subpath', () {
      const two = 'M4 4H8V8H4V4M16 16H20V20H16V16';
      expect(_curves(two).map((c) => c.isClosed), everyElement(isFalse));
      expect(
        _curves(two, closeTouching: true).map((c) => c.isClosed),
        everyElement(isTrue),
      );
      // Touching is not enough to close an open line, and filling closes all.
      const open = 'M4 4H8V8M16 16H20V20';
      expect(
        _curves(open, closeTouching: true).map((c) => c.isClosed),
        everyElement(isFalse),
      );
      final filled = _curves(open, closeAll: true);
      expect(filled.map((c) => c.isClosed), everyElement(isTrue));
      expect(filled.first.length, closeTo(8 + 4 * math.sqrt2, 1e-9));
    });

    test('drawing on after a close starts where the last subpath began', () {
      final c = _curves('M4 4H8V8ZL12 12');
      expect(c, hasLength(2));
      expect(c[1].pointAt(0), const Offset(4, 4));
      expect(c[1].pointAt(99), const Offset(12, 12));
    });

    test('a straight cubic is recognized as a line', () {
      final c = _curves('M2 2C4 4 8 8 12 12').single;
      expect(c.straight.single, 1);
      expect(c.length, closeTo(10 * math.sqrt2, 1e-9));
    });

    test('a cubic that goes nowhere is not there', () {
      final c = _curves('M4 4C4 4 4 4 4 4L8 4').single;
      expect((c.segments, c.length), (1, 4));
    });

    test('a cubic that folds back past its ends is not', () {
      final c = _curves('M2 2C-4 2 18 2 12 2').single;
      expect(c.straight, everyElement(0));
      expect(c.length, greaterThan(10.5));
    });

    test('a cusp still measures and cuts', () {
      final c = _curves('M4 20C24 0 0 0 20 20').single;
      for (var i = 0; i <= 50; i++) {
        final p = c.pointAt(c.length * i / 50);
        expect(p.isFinite, isTrue);
      }
    });

    test('a handle on its own end leaves the other to give the way', () {
      // Both ends of this one have theirs folded away.
      final c = _curves('M4 4C4 4 4 14 20 20').single;
      expect((c.tangentAt(0) - const Offset(0, 1)).distance, lessThan(1e-9));
      final back = _curves('M20 20C4 14 4 4 4 4').single;
      expect(
        (back.tangentAt(back.length) - const Offset(0, -1)).distance,
        lessThan(1e-9),
      );
    });

    test('a polyline is itself', () {
      final c = Polybezier.through(const [
        Offset(0, 0),
        Offset(10, 0),
        Offset(10, 10),
      ]);
      expect(c.length, 20);
      expect(c.pointAt(15), const Offset(10, 5));
      expect(Polybezier.through(const []).length, 0);
      expect(
        Polybezier.through(const [Offset(3, 3)]).pointAt(1),
        const Offset(3, 3),
      );
    });
  });

  group('projection', () {
    // The curves that were drawn, against points of the original projected one
    // by one.
    void check(Polybezier c, PlaneView view, double tolerance) {
      final out = _RecordingPath();
      c.appendProjected(out, view);
      for (var j = 0; j <= 24; j++) {
        final p = c.pointAt(c.length * j / 24);
        final w = view.depth(p.dx, p.dy);
        final q = Offset(view.x(p.dx, p.dy, w), view.y(p.dx, p.dy, w));
        var nearest = double.infinity;
        for (var k = 0; k < out.points.length - 1; k++) {
          nearest = math.min(
            nearest,
            _toSegment(q, out.points[k], out.points[k + 1]),
          );
        }
        expect(nearest, lessThan(tolerance));
      }
    }

    test('curves land where their own points would', () {
      const shapes = [
        'M17 10V8A5 5 0 0 0 7 8v2',
        'M16.5 7.5a4.5 4.5 0 1 1-9 0 4.5 4.5 0 0 1 9 0',
        'M8 3h-.2c-1.68 0-2.52 0-3.16.33a3 3 0 0 0-1.31 1.3C3 5.29 3 6.13 3 7.8V8',
        'M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12Z',
        'M12 21C5 15 2 12 2 8a5 5 0 0 1 10-1a5 5 0 0 1 10 1c0 4-3 7-10 13Z',
      ];
      for (final d in shapes) {
        for (final c in _curves(d)) {
          for (var i = 0; i < 24; i++) {
            check(
              c,
              PlaneView.turned(
                const Offset(12, 12),
                angleX: i.isOdd ? 0.32 : 0,
                angleY: i * math.pi / 12,
                perspective: i < 12 ? 0.0028 : 0.02,
              ),
              // A twenty-fifth of a pixel on a 96 px icon, however strong the
              // perspective.
              0.01,
            );
          }
        }
      }
    });

    test('so do wild ones', () {
      final random = math.Random(3);
      double at() => random.nextDouble() * 24;
      for (var i = 0; i < 80; i++) {
        check(
          _curves(
            'M${at()} ${at()}C${at()} ${at()} ${at()} ${at()} ${at()} ${at()}',
          ).single,
          PlaneView.turned(
            const Offset(12, 12),
            angleX: random.nextDouble() * 0.6,
            angleY: random.nextDouble() * 2 * math.pi,
            perspective: 0.0028,
          ),
          0.04,
        );
      }
    });

    test('agrees with the 4x4 matrix it stands in for', () {
      final random = math.Random(5);
      for (var i = 0; i < 200; i++) {
        final x = random.nextDouble() * 24, y = random.nextDouble() * 24;
        final ax = random.nextDouble() - 0.5;
        final ay = random.nextDouble() * 2 * math.pi;
        final m =
            Matrix4.translationValues(12, 12, 0)
              ..multiply(Matrix4.identity()..setEntry(3, 2, -0.0026))
              ..rotateY(ay)
              ..rotateX(ax)
              ..multiply(Matrix4.translationValues(-12, -12, 0));
        final want = MatrixUtils.transformPoint(m, Offset(x, y));
        final view = PlaneView.turned(
          const Offset(12, 12),
          angleX: ax,
          angleY: ay,
          perspective: 0.0026,
        );
        final w = view.depth(x, y);
        expect(view.x(x, y, w), closeTo(want.dx, 1e-9));
        expect(view.y(x, y, w), closeTo(want.dy, 1e-9));
      }
    });

    test('a point behind the eye is held in front of it', () {
      final view = PlaneView.turned(
        const Offset(12, 12),
        angleY: math.pi / 2,
        perspective: 0.5,
      );
      for (var x = 0.0; x <= 24; x += 1) {
        expect(view.depth(x, 12), greaterThan(0));
      }
    });
  });
}

/// Takes down what is drawn, flattened finely.
class _RecordingPath implements Path {
  final List<Offset> points = <Offset>[];

  @override
  void moveTo(double x, double y) => points.add(Offset(x, y));

  @override
  void lineTo(double x, double y) => points.add(Offset(x, y));

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    final p0 = points.last;
    for (var i = 1; i <= 200; i++) {
      final t = i / 200, u = 1 - t;
      final a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;
      points.add(
        Offset(
          a * p0.dx + b * x1 + c * x2 + d * x3,
          a * p0.dy + b * y1 + c * y2 + d * y3,
        ),
      );
    }
  }

  @override
  void close() => points.add(points.first);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

double _toSegment(Offset p, Offset a, Offset b) {
  final d = b - a;
  if (d.distanceSquared < 1e-18) return (p - a).distance;
  final t = ((p - a).dx * d.dx + (p - a).dy * d.dy) / d.distanceSquared;
  return (p - (a + d * t.clamp(0.0, 1.0))).distance;
}

final class _CapturedPath {
  final Float64List zoom = Float64List.fromList([
    _zoom, 0, 0, 0, 0, _zoom, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, //
  ]);
}
