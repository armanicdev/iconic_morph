import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';

/// An icon in translucent ink, or on its way in or out, is the icon in solid ink,
/// faded as a whole. No line shows through another, nor through a shape.
void main() {
  const faded = Color(0x66000000);
  final icons = Icons.all.map((k, v) => MapEntry(k, IconGeometry.parse(v)));

  /// Expects [painter] to draw what [right] does, give or take a hundredth of an
  /// icon. (Of something faint, a rounding error may be a larger part.)
  Future<void> expectSame(
    WidgetTester tester,
    CustomPainter painter,
    CustomPainter right,
    String reason,
  ) async {
    final off = (await inkOf(
      tester,
      painter,
    )).distanceFrom(await inkOf(tester, right));
    final whole = await inkOf(tester, still(icons['heart']!));
    expect(off / whole.amount, lessThan(0.01), reason: reason);
  }

  group('at rest', () {
    testWidgets('it fades as one, crossings and all', (tester) async {
      for (final MapEntry(key: name, value: icon) in icons.entries) {
        final ink = await inkOf(
          tester,
          Drawing((canvas) => icon.paint(canvas, icon.pen(faded))),
        );
        expect(ink.darkest, closeTo(faded.a, 0.01), reason: name);
      }
    });

    testWidgets('so does a part by itself', (tester) async {
      for (final MapEntry(key: name, value: icon) in icons.entries) {
        for (final piece in icon.pieces) {
          CustomPainter at(double alpha, [Color color = black]) => Drawing(
            (canvas) => piece.paint(canvas, icon.pen(color), alpha: alpha),
          );
          await expectSame(tester, at(0.5), Faded(at(1), 0.5), name);
          final both = await inkOf(tester, at(0.5, faded));
          expect(
            both.darkest,
            closeTo(0.5 * faded.a * piece.opacity, 0.01),
            reason: name,
          );
        }
      }
    });

    testWidgets('it is drawn straight where no part can show through another', (
      tester,
    ) async {
      final apart = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path stroke="red" stroke-width="2" '
        'd="M2 4h20"/><path fill="red" d="M2 14h20v6H2Z"/></svg>',
      );
      expect(
        (Canvas canvas) => apart.paint(canvas, apart.pen(faded)),
        paintsExactlyCountTimes(#saveLayer, 0),
      );
      final ink = await inkOf(
        tester,
        Drawing((canvas) => apart.paint(canvas, apart.pen(faded))),
      );
      expect(ink.darkest, closeTo(faded.a, 0.01));
    });
  });

  group('as it moves', () {
    const effects = <IconEffect>[
      IconSpin3D(),
      IconSpin3D(depthFade: true),
      IconTrimDraw(),
      IconTrace(),
      IconBreathe(),
      IconBlink(),
      IconConverge(),
      IconWeightPulse(),
      IconDetailSpin(),
      IconGridPop(),
      IconLineShrink(),
      IconShuffle(),
      IconInboxRiffle(),
      IconLockEngage(),
      _overlap,
    ];

    testWidgets('every effect fades with it', (tester) async {
      for (final effect in effects) {
        for (final MapEntry(key: name, value: icon) in icons.entries) {
          for (final t in const [0.05, 0.3, 0.5, 0.8]) {
            await expectSame(
              tester,
              effectAt(effect, icon, t, color: faded),
              Faded(effectAt(effect, icon, t), faded.a),
              '$effect on $name at $t',
            );
          }
        }
      }
    });

    testWidgets('light lines are no darker where they cross', (tester) async {
      IconGeometry icon(String d) => IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2">'
        '<path opacity=".4" d="$d"/></svg>',
      );
      final cross = icon('M6 6l12 12M18 6L6 18');
      final plus = icon('M12 4v16M4 12h16');
      const spec = ShapeMorphSpec();
      const plan = IconMorphPlan();
      for (final t in const [0.001, 0.3, 0.5, 0.999]) {
        final clock = AlwaysStoppedAnimation<double>(t);
        for (final (what, painter) in <(Object, CustomPainter)>[
          // Those that do not send every part on a way of its own.
          for (final effect in const <IconEffect>[
            IconSpin3D(),
            IconTrimDraw(),
            IconBreathe(),
            IconBlink(),
            IconWeightPulse(),
            IconGridPop(),
            IconLineShrink(),
          ])
            (effect, effectAt(effect, cross, t)),
          for (final to in [cross, plus]) ...[
            (
              'a line that travels',
              IconicMorphPainter(
                geom: MorphGeometry.build(cross, to, plan),
                plan: plan,
                color: black,
                progress: clock,
              ),
            ),
            (
              'a shape',
              ShapeMorphPainter(
                geometry: ShapeMorphGeometry.build(cross, to, spec),
                color: black,
                animation: clock,
              ),
            ),
          ],
        ]) {
          final ink = await inkOf(tester, painter);
          expect(ink.darkest, lessThan(0.41), reason: '$what at $t');
        }
      }
    });

    testWidgets('so does either morph', (tester) async {
      const spec = ShapeMorphSpec();
      const plan = IconMorphPlan();
      final names = icons.keys.toList();
      for (var i = 0; i < names.length; i++) {
        final a = icons[names[i]]!, b = icons[names[(i + 1) % names.length]]!;
        for (final t in const [0.0, 0.001, 0.3, 0.6, 0.999, 1.0]) {
          final clock = AlwaysStoppedAnimation<double>(t);
          for (final make in <CustomPainter Function(Color)>[
            for (final blur in const [false, true])
              (color) => IconicMorphPainter(
                geom: MorphGeometry.build(a, b, plan),
                plan: plan,
                color: color,
                progress: clock,
                motionBlur: blur,
              ),
            (color) => ShapeMorphPainter(
              geometry: ShapeMorphGeometry.build(a, b, spec),
              color: color,
              animation: clock,
            ),
          ]) {
            await expectSame(
              tester,
              make(faded),
              Faded(make(black), faded.a),
              '${make(faded).runtimeType}, ${names[i]} at $t',
            );
          }
        }
      }
    });
  });

  test('something blurred is faded by a filter', () {
    // With a mere colour, Impeller draws it at full strength where there is nothing
    // else to see.
    const plan = IconMorphPlan();
    final painter = IconicMorphPainter(
      geom: MorphGeometry.build(icons['menu']!, icons['close']!, plan),
      plan: plan,
      color: faded,
      progress: const AlwaysStoppedAnimation<double>(0.4),
      motionBlur: true,
    );
    expect(
      (Canvas canvas) => painter.paint(canvas, const Size.square(24)),
      paints..something(
        (method, args) =>
            method == #saveLayer && (args.last as Paint).colorFilter != null,
      ),
    );
  });

  group('on its way in', () {
    testWidgets('an icon that flips in fades up as one', (tester) async {
      const flip = IconSpin3D.flipIn();
      for (final MapEntry(key: name, value: icon) in icons.entries) {
        for (final t in const [0.1, 0.2, 0.4]) {
          // The same turn, without the fade.
          final solid = IconSpin3D(
            curve: flip.curve,
            fromAngle: flip.fromAngle,
            toAngle: 0,
            perspective: flip.perspective,
          );
          final alpha = Curves.easeOut.transform(flip.curve.transform(t));
          await expectSame(
            tester,
            effectAt(flip, icon, t),
            Faded(effectAt(solid, icon, t), alpha),
            '$name at $t',
          );
        }
      }
    });

    testWidgets('and so do both sides of a cross-fade', (tester) async {
      for (final MapEntry(key: name, value: icon) in icons.entries) {
        await expectSame(
          tester,
          effectAt(_overlap, icon, 0.5),
          Drawing((canvas) {
            // Half way, either is as strong as the other.
            for (final (effect, t) in const [
              (IconSpin3D(), 0.5 / 0.6),
              (IconWeightPulse(), 0.1 / 0.6),
            ]) {
              Faded(
                effectAt(effect, icon, t),
                0.70710678,
              ).paint(canvas, const Size.square(24));
            }
          }),
          name,
        );
      }
    });
  });
}

const IconEffect _overlap = IconSequence([
  IconStep(IconSpin3D(), start: 0, end: 0.6),
  IconStep(IconWeightPulse(), start: 0.4, end: 1),
], duration: Duration(seconds: 1));
