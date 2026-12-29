import 'dart:math' as math;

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

void main() {
  final icons = <String, IconGeometry>{
    for (final e in Icons.all.entries) e.key: IconGeometry.parse(e.value),
  };

  testWidgets('every effect rests as the icon itself', (tester) async {
    for (final MapEntry(key: name, value: effect) in effects.entries) {
      if (name == 'erase') continue; // rests with the icon gone, as it should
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
        // Two pairs of names for the very same settings.
        final same =
            name == other || {name, other}.containsAll(const {'spin'}) && false;
        expect(effect == that, same, reason: '$name and $other');
        if (same) expect(effect.hashCode, that.hashCode);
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
