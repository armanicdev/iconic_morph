import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph/src/easing.dart' show FineCurve;

void main() {
  group('IconicSpringCurve', () {
    test('is a valid Curve: 0 at 0, 1 at 1, strictly monotone at defaults', () {
      const c = IconicSpringCurve();
      expect(c.transform(0), 0);
      expect(c.transform(1), 1);
      var prev = 0.0;
      for (var i = 1; i <= 100; i++) {
        final v = c.transform(i / 100);
        expect(v, greaterThan(prev), reason: 'not monotone at t=${i / 100}');
        prev = v;
      }
    });

    test(
      'has genuine launch velocity and a silk settle (the snap profile)',
      () {
        const c = IconicSpringCurve();
        // Peak velocity up front: well past linear early on…
        expect(c.transform(0.25), greaterThan(0.55));
        // …most of the travel closed by half-time…
        expect(c.transform(0.5), greaterThan(0.85));
        // …and the last tenth is a settle, not a rush.
        expect(1 - c.transform(0.9), lessThan(0.02));
      },
    );

    test('velocity under omega never overshoots', () {
      const c = IconicSpringCurve(omega: 9, velocity: 4);
      for (var i = 0; i <= 100; i++) {
        expect(c.transform(i / 100), lessThanOrEqualTo(1.0000001));
      }
    });

    test('a spring that cannot reach its target by t=1 asserts loudly', () {
      // velocity so negative the normalization flips sign — a silent flip
      // would invert the whole curve.
      expect(
        () => const IconicSpringCurve(omega: 0.5, velocity: -5).transform(0.5),
        throwsAssertionError,
      );
    });

    test('value equality keys on the tuning', () {
      expect(const IconicSpringCurve(), const IconicSpringCurve());
      expect(
        const IconicSpringCurve(),
        isNot(equals(const IconicSpringCurve(omega: 9))),
      );
      expect(
        const IconicSpringCurve().hashCode,
        const IconicSpringCurve().hashCode,
      );
    });
  });

  group('curves to the last digit', () {
    const all = <Curve>[
      IconicEase.glide,
      IconicEase.arrive,
      IconicEase.flight,
      Curves.easeIn,
      Curves.fastLinearToSlowEaseIn,
      Curves.slowMiddle,
      Curves.easeInOutCubicEmphasized,
      Curves.easeInOutBack,
      Cubic(1, 0, 0, 1), // stands upright half way
      Cubic(0, 1, 1, 0), // and lies flat there
    ];

    test('say what Flutter says, as near as it says it', () {
      for (final curve in all) {
        for (var i = 0; i <= 1000; i++) {
          final t = i / 1000;
          // It may be out by a thousandth of the way across.
          final near = [
            for (final d in [-0.002, 0.0, 0.002])
              curve.transform((t + d).clamp(0.0, 1.0)),
          ]..sort();
          expect(
            curve.at(t),
            inInclusiveRange(near.first - 0.002, near.last + 0.002),
            reason: '$curve at $t',
          );
        }
        expect((curve.at(0), curve.at(1)), (0, 1));
      }
    });

    test('but never stand still in between', () {
      // Flutter's does: this is what a line that travels far would show.
      const flight = IconicEase.flight;
      expect(flight.transform(0.5001), flight.transform(0.5));
      for (final curve in all.take(3)) {
        for (var i = 1; i < 10000; i++) {
          final step = curve.at(i / 10000) - curve.at((i - 1) / 10000);
          expect(step, greaterThan(0), reason: '$curve at $i');
          expect(step, lessThan(5e-4), reason: '$curve at $i');
        }
      }
    });

    test('and leave any other curve to itself', () {
      expect(const _Halves(0.1, 0.2, 0.3, 0.4).at(0.4), 0.5);
      expect(Curves.bounceOut.at(0.3), Curves.bounceOut.transform(0.3));
      expect(IconicEase.snap.at(0.3), IconicEase.snap.transform(0.3));
    });
  });

  test('a curve that is not const is equal to the next one like it', () {
    IconEffect spin(Curve curve) => IconSpin3D(curve: curve);
    IconMorphPlan plan(Curve curve) => IconMorphPlan(curve: curve);
    ShapeMorphSpec spec(Curve curve) =>
        ShapeMorphSpec(curve: curve, colorCurve: curve);
    // Two of each kind Flutter has, for there is more than one way to be other.
    Offset at(double at) => Offset(at, at);
    final curves = <Curve Function()>[
      for (final x in [0.1, 0.2]) ...[
        () => Cubic(x, 0, 0, 1),
        () => ThreePointCubic(at(x), at(0.3), at(0.5), at(0.6), at(0.7)),
        () => CatmullRomCurve([at(x), at(0.8)]),
        () => CatmullRomCurve([at(0.3), at(0.8)], tension: x),
        () => Interval(x, 1),
        () => Interval(0, 1, curve: Cubic(x, 0, 0, 1)),
        () => Split(x),
        () => Split(0.5, beginCurve: Cubic(x, 0, 0, 1)),
        () => Split(0.5, endCurve: Cubic(x, 0, 0, 1)),
        () => FlippedCurve(Cubic(x, 0, 0, 1)),
        () => ElasticInCurve(x),
        () => ElasticOutCurve(x),
        () => ElasticInOutCurve(x),
        () => Threshold(x),
        () => SawTooth((10 * x).round()),
      ],
      () => Curves.linear,
      () => IconicSpringCurve(omega: 7),
    ];
    for (final make in [spin, plan, spec]) {
      for (final (i, curve) in curves.indexed) {
        for (final (j, other) in curves.indexed) {
          expect(make(curve()) == make(other()), i == j, reason: '$i, $j');
        }
        expect(make(curve()).hashCode, make(curve()).hashCode, reason: '$i');
      }
    }
    // One of somebody else's, whatever it has inherited, speaks for itself.
    expect(spin(_Halves(0, 0, 1, 1)), isNot(spin(_Halves(0, 0, 1, 1))));
  });

  group('easing options on the specs', () {
    test('ShapeMorphSpec defaults to snap; curves participate in equality', () {
      expect(const ShapeMorphSpec().curve, IconicEase.snap);
      expect(const ShapeMorphSpec().colorCurve, isNull);
      expect(
        const ShapeMorphSpec(),
        isNot(equals(const ShapeMorphSpec(curve: IconicEase.glide))),
      );
      expect(
        const ShapeMorphSpec(),
        isNot(equals(const ShapeMorphSpec(colorCurve: Curves.easeOutCubic))),
      );
    });

    test('IconMorphPlan keeps the signature flight ease as its default', () {
      expect(const IconMorphPlan().curve, IconicEase.flight);
      // The default is bit-identical to the pre-1.8.0 hardcoded worm ease.
      expect(IconicEase.flight, const Cubic(0.25, 1.0, 0.5, 1.0));
      expect(
        const IconMorphPlan(),
        isNot(equals(const IconMorphPlan(curve: IconicEase.snap))),
      );
      expect(
        const IconMorphPlan().copyWith(curve: IconicEase.snap).curve,
        IconicEase.snap,
      );
    });
  });
}

/// A cubic by name only.
class _Halves extends Cubic {
  const _Halves(super.a, super.b, super.c, super.d);

  @override
  double transformInternal(double t) => 0.5;
}
