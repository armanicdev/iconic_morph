import 'dart:math' as math;
import 'dart:ui' show PictureRecorder;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';

/// Every built-in effect, in every form that has a name.
const Map<String, IconEffect> effects = <String, IconEffect>{
  'blink': IconBlink(),
  'breathe': IconBreathe(),
  'converge': IconConverge(),
  'detail spin': IconDetailSpin(),
  'grid pop': IconGridPop(),
  'inbox riffle': IconInboxRiffle(),
  'line shrink': IconLineShrink(),
  'lock engage': IconLockEngage(),
  'shuffle': IconShuffle(),
  'spin': IconSpin3D(),
  'unlock': IconSpin3D.unlock(),
  'flip in': IconSpin3D.flipIn(),
  'idle tilt': IconSpin3D.idleTilt(),
  'trace': IconTrace(),
  'idle trace': IconTrace.idle(),
  'trim draw': IconTrimDraw(),
  'bloom': IconTrimDraw(continuous: false),
  'erase': IconTrimDraw(reversed: true),
  'weight pulse': IconWeightPulse(),
  'heartbeat': IconWeightPulse.heartbeat(),
};

/// Leaves its pen in a state, and fails half way through.
class _Rude extends IconEffect {
  const _Rude();

  @override
  Duration get duration => const Duration(seconds: 1);
  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    paint
      ..strokeWidth *= 1.5
      ..color = paint.color.withValues(alpha: paint.color.a * 0.5);
    if (t == 0.5) throw StateError('half way');
    geom.paint(canvas, paint);
  }
}

/// Somewhere to draw what nobody will look at.
Canvas _canvas() => Canvas(PictureRecorder());

/// Paints the icon and nothing else.
class _Plain extends IconEffect with IconEffectEquality {
  const _Plain();

  @override
  Duration get duration => const Duration(seconds: 1);
  @override
  List<Object?> get props => const <Object?>[];
  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) => geom.paint(canvas, paint);
}

void main() {
  final icons = <String, IconGeometry>{
    for (final e in Icons.all.entries) e.key: IconGeometry.parse(e.value),
  };

  testWidgets('every effect rests as the icon itself', (tester) async {
    for (final MapEntry(key: name, value: effect) in effects.entries) {
      for (final MapEntry(key: icon, value: geometry) in icons.entries) {
        final rest = await inkOf(
          tester,
          effectAt(effect, geometry, effect.restValue),
        );
        final plain = await inkOf(tester, still(geometry));
        expect(
          rest.differenceFrom(plain),
          lessThan(0.002),
          reason: '$name on $icon',
        );
      }
    }
  });

  testWidgets('no effect jumps as it sets off or arrives', (tester) async {
    const soon = 1e-4;
    for (final MapEntry(key: name, value: effect) in effects.entries) {
      for (final MapEntry(key: icon, value: geometry) in icons.entries) {
        final full = (await inkOf(tester, still(geometry))).amount;
        for (final (a, b) in const [(0.0, soon), (1 - soon, 1.0)]) {
          final x = await inkOf(tester, effectAt(effect, geometry, a));
          final y = await inkOf(tester, effectAt(effect, geometry, b));
          final change = x.differenceFrom(y) * math.max(x.amount, y.amount);
          expect(change / full, lessThan(0.03), reason: '$name on $icon at $a');
        }
      }
    }
  });

  testWidgets('every effect paints every icon at every moment', (tester) async {
    for (final MapEntry(key: name, value: effect) in effects.entries) {
      for (final MapEntry(key: icon, value: geometry) in icons.entries) {
        final full = (await inkOf(tester, still(geometry), px: 48)).amount;
        for (var i = 0; i <= 8; i++) {
          final ink = await inkOf(
            tester,
            effectAt(effect, geometry, i / 8),
            px: 48,
          );
          // Nothing a passing pen or a swelling line does doubles an icon.
          expect(
            ink.amount,
            lessThan(full * 2),
            reason: '$name on $icon at $i/8',
          );
        }
      }
    }
  });

  testWidgets('effects move without a jump', (tester) async {
    // In a hundredth of its time an effect never changes the whole picture,
    // though a detail spin at full tilt comes close. Catches phases that do not
    // meet.
    final geometry = icons['primitives']!;
    final full = (await inkOf(tester, still(geometry), px: 64)).amount;
    for (final MapEntry(key: name, value: effect) in effects.entries) {
      var before = await inkOf(tester, effectAt(effect, geometry, 0), px: 64);
      for (var i = 1; i <= 100; i++) {
        final now = await inkOf(
          tester,
          effectAt(effect, geometry, i / 100),
          px: 64,
        );
        final change =
            now.differenceFrom(before) *
            math.max(1, math.max(now.amount, before.amount));
        expect(change / full, lessThan(0.95), reason: '$name at $i%');
        before = now;
      }
    }
  });

  test('effects are equal when their settings are', () {
    for (final MapEntry(key: name, value: effect) in effects.entries) {
      for (final MapEntry(key: other, value: that) in effects.entries) {
        expect(effect == that, name == other, reason: '$name and $other');
      }
    }
    // Not only const ones, which are the same object to begin with.
    IconEffect fresh(double spread) => IconConverge(spread: spread);
    expect(fresh(2), fresh(2));
    expect(fresh(2).hashCode, fresh(2).hashCode);
    expect(fresh(2), isNot(fresh(3)));
    IconEffect accents(Set<int> i) => IconDetailSpin(accentIndices: i);
    expect(accents({1, 2}), accents({2, 1}));
    expect(accents({1, 2}).hashCode, accents({2, 1}).hashCode);
    expect(accents({1}), isNot(accents({2})));
    expect(const IconDetailSpin(), isNot(accents({})));
  });

  test('every setting counts when effects are compared', () {
    const other = Duration(seconds: 9);
    const h = Spin3DAxis.horizontal;
    const red = Color(0xFFFF0000);
    // Each effect, and every way of changing one thing about it. One that its
    // props forgot would be equal to the plain one, and go unnoticed on screen.
    const variations = <(IconEffect, List<IconEffect>)>[
      (
        IconBlink(),
        [
          IconBlink(duration: other),
          IconBlink(eyeMaxHeight: 9),
          IconBlink(eyeRegion: 0.9),
          IconBlink(blinkFraction: 0.9),
          IconBlink(minOpen: 0.9),
        ],
      ),
      (
        IconBreathe(),
        [
          IconBreathe(duration: other),
          IconBreathe(amplitude: 9),
          IconBreathe(curve: Curves.bounceIn),
        ],
      ),
      (
        IconConverge(),
        [
          IconConverge(duration: other),
          IconConverge(curve: Curves.bounceIn),
          IconConverge(spread: 9),
          IconConverge(stagger: 0.9),
        ],
      ),
      (
        IconDetailSpin(),
        [
          IconDetailSpin(duration: other),
          IconDetailSpin(turns: 9),
          IconDetailSpin(axis: h),
          IconDetailSpin(perspective: 0.9),
          IconDetailSpin(accentIndices: {9}),
        ],
      ),
      (
        IconGridPop(),
        [
          IconGridPop(duration: other),
          IconGridPop(scaleAmp: 9),
          IconGridPop(spinTurns: 9),
          IconGridPop(tiltAmp: 9),
          IconGridPop(perspective: 0.9),
        ],
      ),
      (
        IconInboxRiffle(),
        [
          IconInboxRiffle(duration: other),
          IconInboxRiffle(drop: 9),
          IconInboxRiffle(rise: 9),
          IconInboxRiffle(holdTray: 9),
          IconInboxRiffle(backOutEnd: 0.9),
          IconInboxRiffle(frontOutStart: 0.9),
          IconInboxRiffle(frontOutEnd: 0.9),
          IconInboxRiffle(frontInEnd: 0.9),
          IconInboxRiffle(backInStart: 0.9),
        ],
      ),
      (
        IconLineShrink(),
        [
          IconLineShrink(duration: other),
          IconLineShrink(shrink: 9),
          IconLineShrink(span: 0.9),
        ],
      ),
      (
        IconLockEngage(),
        [
          IconLockEngage(duration: other),
          IconLockEngage(spinTurns: 9),
          IconLockEngage(grow: 9),
          IconLockEngage(bob: 9),
          IconLockEngage(dotMaxExtent: 9),
        ],
      ),
      (
        IconShuffle(),
        [
          IconShuffle(duration: other),
          IconShuffle(drop: 9),
          IconShuffle(enter: 9),
          IconShuffle(span: 0.9),
          IconShuffle(holdBottom: 9),
        ],
      ),
      (
        IconSpin3D(),
        [
          IconSpin3D(duration: other),
          IconSpin3D(curve: Curves.bounceIn),
          IconSpin3D(fromAngle: 9),
          IconSpin3D(toAngle: 9),
          IconSpin3D(axis: h),
          IconSpin3D(perspective: 0.9),
          IconSpin3D(depthFade: true),
          IconSpin3D(depthFadeFloor: 0.9),
          IconSpin3D(fadeIn: true),
          IconSpin3D(loops: true),
          IconSpin3D(autoReverse: true),
          IconSpin3D(restValue: 0.9),
        ],
      ),
      (
        IconTrace(),
        [
          IconTrace(duration: other),
          IconTrace(curve: Curves.bounceIn),
          IconTrace(tailFraction: 0.9),
          IconTrace(intensity: 0.9),
          IconTrace(glow: red),
          IconTrace(loops: true),
        ],
      ),
      (
        IconTrimDraw(),
        [
          IconTrimDraw(duration: other),
          IconTrimDraw(curve: Curves.bounceIn),
          IconTrimDraw(continuous: false),
          IconTrimDraw(reversed: true),
          IconTrimDraw(loops: true),
          IconTrimDraw(fade: 0.9),
        ],
      ),
      (
        IconWeightPulse(),
        [
          IconWeightPulse(duration: other),
          IconWeightPulse(weightGain: 9),
          IconWeightPulse(scaleGain: 9),
          IconWeightPulse(loops: true),
          IconWeightPulse(autoReverse: true),
        ],
      ),
    ];
    for (final (plain, changed) in variations) {
      expect(
        <IconEffect>{plain, ...changed},
        hasLength(changed.length + 1),
        reason: '${plain.runtimeType}',
      );
    }
  });

  group('IconSpin3D', () {
    testWidgets('narrows the shape and not the line', (tester) async {
      final bar = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill="none" stroke="red" '
        'stroke-width="2" stroke-linecap="round" d="M4 4v16M20 4v16"/></svg>',
      );
      final edgeOn = await inkOf(
        tester,
        effectAt(
          const IconSpin3D(fromAngle: math.pi / 2, toAngle: math.pi / 2),
          bar,
          0,
        ),
      );
      // Both bars fold onto the middle, still two units wide.
      expect(edgeOn.bounds.width, closeTo(8, 1));
      expect(edgeOn.bounds.center.dx, closeTo(48, 1));
    });

    testWidgets('a silhouette keeps a sliver of thickness edge-on', (
      tester,
    ) async {
      final edgeOn = await inkOf(
        tester,
        effectAt(
          const IconSpin3D(fromAngle: math.pi / 2, toAngle: math.pi / 2),
          icons['ring']!,
          0,
        ),
      );
      expect(edgeOn.amount, greaterThan(20));
      // However it comes to be seen that way.
      final heart = icons['heartSolid']!;
      final whole = await inkOf(tester, still(heart), px: 48);
      for (final effect in const <IconEffect>[IconSpin3D(), IconDetailSpin()]) {
        for (var i = 180; i <= 450; i++) {
          final ink = await inkOf(
            tester,
            effectAt(effect, heart, i / 900),
            px: 48,
          );
          expect(
            ink.amount / whole.amount,
            greaterThan(0.04),
            reason: '$effect',
          );
        }
      }
    });

    test('a turn never makes the icon drift', () {
      const spin = IconSpin3D();
      for (var a = 0.0; a < 6.3; a += 0.3) {
        expect(
          spin.projectPoint(const Offset(12, 12), a, 12),
          const Offset(12, 12),
        );
        expect(spin.projectPoint(const Offset(20, 12), a, 12).dy, 12);
      }
    });
  });

  group('IconTrimDraw', () {
    testWidgets('draws steadily more, and erases steadily less', (
      tester,
    ) async {
      for (final icon in ['menu', 'heart', 'ring', 'duotone']) {
        for (final (effect, sign) in const [
          (IconTrimDraw(), 1),
          (IconTrimDraw(continuous: false), 1),
          (IconTrimDraw(reversed: true), -1),
        ]) {
          var before = sign > 0 ? 0.0 : double.infinity;
          for (var i = 0; i <= 12; i++) {
            final now =
                (await inkOf(
                  tester,
                  effectAt(effect, icons[icon]!, i / 12),
                )).amount;
            expect(
              sign * now,
              greaterThanOrEqualTo(sign * before - 3),
              reason: '$icon at $i',
            );
            before = now;
          }
        }
      }
    });

    testWidgets('one pen finishes a line before it starts the next', (
      tester,
    ) async {
      final half = await inkOf(
        tester,
        effectAt(const IconTrimDraw(curve: Curves.linear), icons['menu']!, 0.5),
      );
      expect(half.at(48, 24), 1); // first bar whole
      expect(half.at(24, 48), 1); // second half drawn
      expect(half.at(76, 48), 0);
      expect(half.at(24, 72), 0); // third not begun
    });
  });

  group('IconLineShrink', () {
    testWidgets('shortens the line and leaves its weight alone', (
      tester,
    ) async {
      final bar = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill="none" stroke="red" '
        'stroke-width="2" stroke-linecap="round" d="M12 2v20"/></svg>',
      );
      final short = await inkOf(
        tester,
        effectAt(const IconLineShrink(span: 1), bar, 0.5),
      );
      expect(short.bounds.height, closeTo((10 + 2) * 4, 2));
      expect(short.bounds.width, closeTo(2 * 4, 1));
    });
  });

  group('IconLineShrink', () {
    testWidgets('shortens a slanting line along its slant', (tester) async {
      final slash = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill="none" stroke="red" '
        'stroke-linecap="round" d="M4 4 20 20"/></svg>',
      );
      final short = await inkOf(
        tester,
        effectAt(const IconLineShrink(span: 1), slash, 0.5),
      );
      expect(short.bounds.width, closeTo(short.bounds.height, 1));
      // Ten shorter along the line is seven each way, on a line one unit wide.
      final each = 16 - 10 / math.sqrt2 + 1;
      expect(short.bounds.width / 4, closeTo(each, 0.5));
      expect(short.bounds.center.dx, closeTo(48, 1));
    });
  });

  group('IconInboxRiffle', () {
    // A lid over a tray, as an inbox is drawn.
    final inbox = IconGeometry.parse(
      '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2">'
      '<path d="M7 4h10v5H7z"/><path d="M3 12h18v8H3z"/></svg>',
    );

    testWidgets('a returning sheet rises into its slot from below', (
      tester,
    ) async {
      Future<double> top(double t) async {
        final ink = await inkOf(
          tester,
          effectAt(const IconInboxRiffle(), inbox, t),
        );
        // The lid alone: look above the tray.
        for (var y = 0; y < 44; y++) {
          for (var x = 0; x < 96; x++) {
            if (ink.at(x, y) > 0.3) return y.toDouble();
          }
        }
        return double.infinity;
      }

      final rest = await top(0);
      expect(await top(0.85), greaterThan(rest));
      expect(await top(0.95), greaterThanOrEqualTo(rest));
      expect(await top(1), rest);
    });

    testWidgets('hides nothing the icon shows at rest', (tester) async {
      // Papers drawn on the tray and not behind it.
      final icon = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2">'
        '<path d="M8 8h8M8 12h8"/><path d="M3 4h18v16H3Z"/></svg>',
      );
      final whole = await inkOf(tester, still(icon));
      final first = await inkOf(
        tester,
        effectAt(const IconInboxRiffle(), icon, 1e-4),
      );
      expect(first.differenceFrom(whole), lessThan(0.01));
    });

    testWidgets('looks through a hole in a solid sheet', (tester) async {
      // A light tile, and on it a ring that is all there is of the tray.
      final icon = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="red"><path opacity=".3" d="M4 3h16v16H4Z"'
        '/><path fill-rule="evenodd" d="M12 5a7 7 0 1 0 0 14 7 7 0 0 0 0-14Zm0 '
        '3a4 4 0 1 1 0 8 4 4 0 0 1 0-8Z"/></svg>',
      );
      final whole = await inkOf(tester, still(icon));
      final first = await inkOf(
        tester,
        effectAt(const IconInboxRiffle(), icon, 1e-4),
      );
      expect(whole.at(48, 48), closeTo(0.3, 0.01));
      expect(first.differenceFrom(whole), lessThan(0.01));
    });

    testWidgets('a sheet behind the tray does not show through it', (
      tester,
    ) async {
      final ink = await inkOf(
        tester,
        effectAt(const IconInboxRiffle(drop: 10), inbox, 0.2),
      );
      // Inside the tray, away from its edges, nothing.
      for (var y = 54; y < 74; y++) {
        expect(ink.at(48, y), 0);
        expect(ink.at(30, y), 0);
      }
    });
  });

  group('IconBlink', () {
    final face = IconGeometry.parse(
      '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
      'stroke-linecap="round"><path d="M8 7v2M16 7v2M8 16c2 2 6 2 8 0"/></svg>',
    );

    testWidgets('shuts the eyes and leaves the mouth', (tester) async {
      const blink = IconBlink();
      final shut = await inkOf(
        tester,
        effectAt(blink, face, blink.stillFrom / 2),
      );
      final open = await inkOf(tester, effectAt(blink, face, 0.5));
      double rows(Ink ink, int from, int to) {
        var sum = 0.0;
        for (var y = from; y < to; y++) {
          for (var x = 0; x < 96; x++) {
            sum += ink.at(x, y);
          }
        }
        return sum;
      }

      expect(rows(shut, 20, 44), lessThan(rows(open, 20, 44) * 0.2));
      expect(rows(shut, 56, 96), closeTo(rows(open, 56, 96), 0.5));
    });
  });

  testWidgets('IconShuffle leaves as many at the bottom as it is told', (
    tester,
  ) async {
    final menu = icons['menu']!;
    // Every line but the lowest, half way through being dealt anew.
    final ink = await inkOf(
      tester,
      effectAt(const IconShuffle(holdBottom: 1), menu, 0.3),
    );
    final whole = await inkOf(tester, still(menu));
    for (var x = 20; x < 76; x++) {
      expect(ink.at(x, 72), whole.at(x, 72));
    }
    expect(ink.differenceFrom(whole), greaterThan(0.1));
  });

  group('IconTrace', () {
    testWidgets('lights the line without adding to it', (tester) async {
      for (final icon in ['heart', 'menu']) {
        final lit = await inkOf(
          tester,
          effectAt(const IconTrace(), icons[icon]!, 0.5),
        );
        final plain = await inkOf(tester, still(icons[icon]!));
        // Painting over a soft edge firms it up a little, and no more.
        expect(lit.differenceFrom(plain), lessThan(0.03), reason: icon);
      }
    });

    testWidgets('rises evenly out of a line that has no brighter colour', (
      tester,
    ) async {
      const px = 288;
      final line = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
        'stroke-linecap="round"><path d="M2 12h20"/></svg>',
      );
      final ink = await inkOf(
        tester,
        effectAt(
          const IconTrace(tailFraction: 0.6),
          line,
          0.5,
          color: const Color(0xFFFFFFFF),
        ),
        px: px.toDouble(),
      );
      for (var x = 40; x < 200; x++) {
        final before = ink.at(x - 3, px ~/ 2), now = ink.at(x, px ~/ 2);
        expect(
          now,
          greaterThanOrEqualTo(before - 0.01),
          reason: 'a rung at $x',
        );
        expect(now - before, lessThan(0.06), reason: 'a step at $x');
      }
      expect(ink.at(216, px ~/ 2), closeTo(1, 0.01), reason: 'its head');
      expect(ink.at(30, px ~/ 2), closeTo(0.35, 0.01));
    });

    testWidgets('leaves what is dark in a duotone icon as dark as it was', (
      tester,
    ) async {
      final duotone = icons['duotone']!;
      const white = Color(0xFFFFFFFF);
      final plain = await inkOf(tester, still(duotone));
      final dimmed = 1 - 0.65 * math.sin(math.pi * 0.5);
      final lit = await inkOf(
        tester,
        effectAt(const IconTrace(), duotone, 0.5, color: white),
      );
      for (var y = 0; y < 96; y++) {
        for (var x = 0; x < 96; x++) {
          expect(lit.at(x, y), greaterThan(plain.at(x, y) * dimmed - 0.02));
        }
      }
    });
  });

  group('IconSequence', () {
    testWidgets('plays its steps in turn, and only one at a time', (
      tester,
    ) async {
      const sequence = IconSequence([
        IconStep(IconTrimDraw(), start: 0, end: 0.5),
        IconStep(IconSpin3D(), start: 0.5, end: 1),
      ], duration: Duration(seconds: 1));
      final heart = icons['heart']!;
      final drawing = await inkOf(tester, effectAt(sequence, heart, 0.25));
      final alone = await inkOf(
        tester,
        effectAt(const IconTrimDraw(), heart, 0.5),
      );
      expect(drawing.differenceFrom(alone), 0);
      final turning = await inkOf(tester, effectAt(sequence, heart, 0.7));
      final spin = await inkOf(
        tester,
        effectAt(const IconSpin3D(), heart, 0.4),
      );
      expect(turning.differenceFrom(spin), lessThan(1e-6));
    });

    testWidgets('cross-fades steps that overlap', (tester) async {
      final heart = icons['heart']!;
      const both = IconSequence([
        IconStep(_Plain(), start: 0, end: 0.6),
        IconStep(_Plain(), start: 0.4, end: 1),
      ], duration: Duration(seconds: 1));
      final alone = (await inkOf(tester, still(heart))).amount;
      // The same picture on either side: it holds steady all the way through.
      for (var i = 0; i <= 20; i++) {
        final ink = await inkOf(tester, effectAt(both, heart, i / 20));
        expect(ink.amount / alone, closeTo(1, 0.1), reason: 'at ${i / 20}');
      }
      const next = IconSequence([
        IconStep(_Plain(), start: 0, end: 0.6),
        IconStep(IconTrimDraw(reversed: true), start: 0.4, end: 1),
      ], duration: Duration(seconds: 1));
      final before = await inkOf(tester, effectAt(next, heart, 0.3999));
      final after = await inkOf(tester, effectAt(next, heart, 0.4001));
      expect(after.differenceFrom(before), lessThan(0.01));
    });

    testWidgets('shows the icon until the first step sets out', (tester) async {
      const late = IconSequence([
        IconStep(IconSpin3D(), start: 0.3, end: 1),
      ], duration: Duration(seconds: 1));
      for (final icon in icons.values) {
        final whole = await inkOf(tester, still(icon));
        for (final t in const [0.0, 0.1, 0.299]) {
          final ink = await inkOf(tester, effectAt(late, icon, t));
          expect(ink.differenceFrom(whole), lessThan(0.01));
        }
      }
      // Or what there is of it: a line that draws itself on is not there yet.
      const drawn = IconSequence([
        IconStep(IconTrimDraw(), start: 0.3, end: 1),
      ], duration: Duration(seconds: 1));
      final heart = icons['heart']!;
      expect((await inkOf(tester, effectAt(drawn, heart, 0.1))).amount, 0);
      // And with no steps at all there is nothing to wait for.
      const none = IconSequence([], duration: Duration(seconds: 1));
      final ink = await inkOf(tester, effectAt(none, heart, 0.5));
      expect(ink.differenceFrom(await inkOf(tester, still(heart))), 0);
    });

    testWidgets('may have a step that takes no time', (tester) async {
      const flash = IconSequence([
        IconStep(IconTrimDraw(), start: 0.5, end: 0.5),
      ], duration: Duration(seconds: 1));
      final heart = icons['heart']!;
      expect((await inkOf(tester, effectAt(flash, heart, 0.4))).amount, 0);
      final ink = await inkOf(tester, effectAt(flash, heart, 0.5));
      expect(ink.differenceFrom(await inkOf(tester, still(heart))), 0);
    });

    testWidgets('gives each step a pen of its own', (tester) async {
      const rude = IconSequence([
        IconStep(_Rude(), start: 0, end: 0.6),
        IconStep(_Plain(), start: 0.4, end: 1),
      ], duration: Duration(seconds: 1));
      final heart = icons['heart']!;
      final last = await inkOf(tester, effectAt(rude, heart, 0.8));
      expect(last.differenceFrom(await inkOf(tester, still(heart))), 0);
    });

    test('is equal to another with the same steps at the same times', () {
      IconSequence of(double end, {bool loops = false}) => IconSequence(
        <IconStep>[
          IconStep(const IconTrimDraw(), start: 0, end: end),
          IconStep(const IconSpin3D(), start: end, end: 1),
        ],
        duration: const Duration(seconds: 1),
        loops: loops,
      );
      expect(of(0.5), of(0.5));
      expect(of(0.5).hashCode, of(0.5).hashCode);
      expect(of(0.5), isNot(of(0.6)));
      expect(of(0.5), isNot(of(0.5, loops: true)));
    });
  });

  testWidgets('what an effect does to its pen is over with the frame', (
    tester,
  ) async {
    final clock = AnimationController(vsync: const TestVSync());
    addTearDown(clock.dispose);
    final heart = icons['heart']!;
    final painter = IconEffectPainter(
      effect: const _Rude(),
      geom: heart,
      color: black,
      progress: clock,
    );
    final first = await inkOf(tester, painter);
    final second = await inkOf(tester, painter);
    expect(second.differenceFrom(first), 0);
    // Not even an effect that fails half way through leaves anything behind.
    clock.value = 0.5;
    expect(
      () => painter.paint(_canvas(), const Size.square(96)),
      throwsStateError,
    );
    clock.value = 0;
    expect((await inkOf(tester, painter)).differenceFrom(first), 0);
  });

  test('a stretch of a line can be asked for by its ends', () {
    final bar = IconGeometry.parse(Icons.menu).contours.first;
    Rect boxOf(void Function(Path path) draw) {
      final path = Path();
      draw(path);
      return path.getBounds();
    }

    final first = boxOf((p) => appendContourUpTo(p, bar, 4));
    expect((first.left, first.right), (4, 8));
    final middle = boxOf((p) => appendContourRange(p, bar, 6, 10));
    expect((middle.left, middle.right), (10, 14));
  });

  group('tintStroke', () {
    test('returns the pen itself when nothing changes', () {
      final pen = Paint()..color = const Color(0x80112233);
      expect(identical(tintStroke(pen, 1), pen), isTrue);
      expect(identical(tintStroke(pen, 2), pen), isTrue);
    });

    test('multiplies alpha and moves colour, keeping the rest', () {
      final pen =
          Paint()
            ..color = const Color(0x80000000)
            ..strokeWidth = 3
            ..style = PaintingStyle.stroke
            ..blendMode = BlendMode.plus;
      final half = tintStroke(pen, 0.5);
      expect(half.color.a, closeTo(0x80 / 255 / 2, 1e-3));
      expect((half.strokeWidth, half.blendMode), (3, BlendMode.plus));
      final lit = tintStroke(
        pen,
        1,
        toward: const Color(0x80FFFFFF),
        towardT: 1,
      );
      expect(lit.color.r, closeTo(1, 1e-3));
      expect(pen.color.a, closeTo(0x80 / 255, 1e-3));
      expect(pen.strokeWidth, 3);
    });
  });
}
