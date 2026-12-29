import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';

/// Two synthetic SIBLING icons sharing an identical two-line "frame":
///  * A carries a face-ish set — two short "eyes" and a long "smile" curve.
///  * B carries a verdict-ish set — a "stem" line and a hair-length "dot".
const String _svgA =
    '<svg viewBox="0 0 24 24"><path d="M2 2H22M2 22H22'
    'M8 8v2M16 8v2M8 16c2 2 6 2 8 0"/></svg>';
const String _svgB =
    '<svg viewBox="0 0 24 24"><path d="M2 2H22M2 22H22'
    'M12 7v6M12 16h.01"/></svg>';

void main() {
  final a = IconGeometry.parse(_svgA);
  final b = IconGeometry.parse(_svgB);

  group('ShapeMorphGeometry.build', () {
    test('identical contours are detected as still chrome, not animated', () {
      final g = ShapeMorphGeometry.build(a, b, const ShapeMorphSpec());
      // A has 5 contours (2 frame + 2 eyes + smile), B has 4 (2 frame +
      // stem + dot). The two frame lines match on both sides, so the moving
      // sets partition the REMAINDER: 3 from A, 2 from B.
      expect(
        g.pairs.length * 2 + g.exits.length + g.enters.length,
        (5 - 2) + (4 - 2),
      );
      expect(g.still, hasLength(2));
      expect(g.viewBox, 24);
    });

    test('explicit anchors pair the named features; the rest exits', () {
      final g = ShapeMorphGeometry.build(
        a,
        b,
        const ShapeMorphSpec(
          autoPair: false,
          // smile (centroid ≈ (12, 16.7)) → dot (12, 16).
          pairs: [(Offset(12, 17), Offset(12, 16))],
        ),
      );
      expect(g.pairs.length, 1);
      // The two eyes leave; the stem arrives.
      expect(g.exits.length, 2);
      expect(g.enters.length, 1);
      // Paired lists are resampled to a common count.
      expect(g.pairs.single.from.length, g.pairs.single.to.length);
      // The pair really is smile → dot: its target collapses near (12, 16).
      for (final p in g.pairs.single.to) {
        expect((p - const Offset(12, 16)).distance, lessThan(0.5));
      }
    });

    test('autoPair pairs the dominant remainder on asymmetric counts', () {
      final g = ShapeMorphGeometry.build(a, b, const ShapeMorphSpec());
      // 3 movers from A, 2 targets in B → 2 pairs + 1 exit + 0 enters.
      expect(g.pairs.length, 2);
      expect(g.exits.length, 1);
      expect(g.enters, isEmpty);
    });

    test('a double-booked explicit anchor is skipped, not applied twice', () {
      final g = ShapeMorphGeometry.build(
        a,
        b,
        const ShapeMorphSpec(
          autoPair: false,
          // Both entries resolve to the SAME smile/dot pair — the second must
          // be dropped (its contours are already consumed by the first, so
          // the anchors re-resolve to different remaining contours instead).
          pairs: [
            (Offset(12, 17), Offset(12, 16)),
            (Offset(12, 17), Offset(12, 16)),
          ],
        ),
      );
      // First entry pairs smile→dot; the second's anchors then resolve to the
      // nearest REMAINING contours (an eye → the stem) — 2 pairs, no dupes.
      expect(g.pairs.length, 2);
      expect(g.exits.length, 1);
    });
  });

  group('ShapeMorphPainter', () {
    testWidgets('paints every phase without exception and honours the clock', (
      tester,
    ) async {
      final controller = AnimationController(
        vsync: tester,
        duration: const Duration(milliseconds: 100),
      );
      addTearDown(controller.dispose);
      final geom = ShapeMorphGeometry.build(a, b, const ShapeMorphSpec());

      await tester.pumpWidget(
        Center(
          child: CustomPaint(
            size: const Size.square(64),
            painter: ShapeMorphPainter(
              geometry: geom,
              animation: controller,
              color: const Color(0xFF0000FF),
              colorEnd: const Color(0xFF00FF00),
              chromeColor: const Color(0xFF000000),
              chromeColorEnd: const Color(0xFF888888),
            ),
          ),
        ),
      );
      for (final v in [0.0, 0.25, 0.5, 0.75, 1.0]) {
        controller.value = v;
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'clock at $v');
      }
    });

    testWidgets(
      'a BUSY icon (many unpaired contours) still paints — the stagger '
      'cascade must never overflow its window',
      (tester) async {
        // 16 exiting bars against 1 arriving line: (n-1)·stagger would exceed 1
        // un-normalized, making the per-contour window width negative.
        final busy = IconGeometry.parse(
          '<svg viewBox="0 0 24 24"><path d="'
          '${List.generate(16, (i) => 'M2 ${i + 4}H22').join()}'
          '"/></svg>',
        );
        final lone = IconGeometry.parse(
          '<svg viewBox="0 0 24 24"><path d="M12 2V22"/></svg>',
        );
        final controller = AnimationController(
          vsync: tester,
          duration: const Duration(milliseconds: 100),
        );
        addTearDown(controller.dispose);
        final geom = ShapeMorphGeometry.build(
          busy,
          lone,
          const ShapeMorphSpec(autoPair: false),
        );
        expect(geom.exits.length, 16);

        await tester.pumpWidget(
          Center(
            child: CustomPaint(
              size: const Size.square(64),
              painter: ShapeMorphPainter(
                geometry: geom,
                animation: controller,
                color: const Color(0xFF000000),
              ),
            ),
          ),
        );
        for (var i = 0; i <= 10; i++) {
          controller.value = i / 10;
          await tester.pump();
          expect(tester.takeException(), isNull, reason: 'clock at ${i / 10}');
        }
      },
    );

    testWidgets('a dedicated colorCurve paints every phase exception-free', (
      tester,
    ) async {
      final controller = AnimationController(
        vsync: tester,
        duration: const Duration(milliseconds: 100),
      );
      addTearDown(controller.dispose);
      const spec = ShapeMorphSpec(colorCurve: Curves.easeOutCubic);
      final geom = ShapeMorphGeometry.build(a, b, spec);

      await tester.pumpWidget(
        Center(
          child: CustomPaint(
            size: const Size.square(64),
            painter: ShapeMorphPainter(
              geometry: geom,
              animation: controller,
              spec: spec,
              color: const Color(0xFF0000FF),
              colorEnd: const Color(0xFF00FF00),
            ),
          ),
        ),
      );
      for (final v in [0.0, 0.3, 0.7, 1.0]) {
        controller.value = v;
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'ink clock at $v');
      }
    });
  });

  final icons = <String, IconGeometry>{
    for (final e in Icons.all.entries) e.key: IconGeometry.parse(e.value),
  };

  IconGeometry lines(String d) => IconGeometry.parse(
    '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
    'stroke-linecap="round" stroke-linejoin="round"><path d="$d"/></svg>',
  );

  CustomPainter shape(
    IconGeometry from,
    IconGeometry to,
    double t, {
    ShapeMorphSpec spec = const ShapeMorphSpec(curve: Curves.linear),
  }) => ShapeMorphPainter(
    geometry: ShapeMorphGeometry.build(from, to, spec),
    spec: spec,
    animation: AlwaysStoppedAnimation<double>(t),
    color: black,
  );

  group('the picture', () {
    testWidgets('begins as one icon and ends as the other, to the pixel', (
      tester,
    ) async {
      for (final a in icons.entries) {
        for (final b in icons.entries) {
          final start = await inkOf(tester, shape(a.value, b.value, 0));
          final end = await inkOf(tester, shape(a.value, b.value, 1));
          final name = '${a.key} to ${b.key}';
          final from = await inkOf(tester, still(a.value));
          final to = await inkOf(tester, still(b.value));
          expect(start.differenceFrom(from), lessThan(0.01), reason: name);
          expect(end.differenceFrom(to), lessThan(0.01), reason: name);
        }
      }
    });

    testWidgets('sets off from and arrives at those very pictures', (
      tester,
    ) async {
      // The first and last moments of the blend are the icons too, so nothing
      // pops as it starts or lands.
      for (final (a, b) in const [
        ('menu', 'close'),
        ('heart', 'heartSolid'),
        ('heartSolid', 'ring'),
      ]) {
        final start = await inkOf(tester, shape(icons[a]!, icons[b]!, 0.001));
        final end = await inkOf(tester, shape(icons[a]!, icons[b]!, 0.999));
        final from = await inkOf(tester, still(icons[a]!));
        final to = await inkOf(tester, still(icons[b]!));
        expect(start.differenceFrom(from), lessThan(0.04), reason: '$a to $b');
        expect(end.differenceFrom(to), lessThan(0.04), reason: '$a to $b');
      }
    });

    testWidgets('an outline fills in on its way to a solid', (tester) async {
      final outline = icons['heart']!, solid = icons['heartSolid']!;
      var before = 0.0;
      for (var i = 0; i <= 8; i++) {
        final ink = await inkOf(tester, shape(outline, solid, i / 8));
        final middle = ink.at(48, 52);
        expect(middle, greaterThanOrEqualTo(before - 1e-6));
        before = middle;
      }
      expect(before, 1);
    });

    testWidgets('a hole with no counterpart closes', (tester) async {
      final ring = icons['ring']!, solid = icons['heartSolid']!;
      final g = ShapeMorphGeometry.build(ring, solid, const ShapeMorphSpec());
      expect(g.pairs, hasLength(1));
      expect((await inkOf(tester, shape(ring, solid, 0.2))).at(48, 48), 0);
      expect((await inkOf(tester, shape(ring, solid, 0.99))).at(40, 52), 1);
    });
  });

  group('solids', () {
    IconGeometry solid(String d) => IconGeometry.parse(
      '<svg viewBox="0 0 24 24"><path fill="red" fill-rule="evenodd" '
      'd="$d"/></svg>',
    );
    // Two round windows, side by side and one above the other.
    final beside = solid(
      'M2 2h20v20H2ZM5 12a3 3 0 1 0 6 0 3 3 0 1 0-6 0ZM13 12a3 3 0 1 0 6 0 3 3 '
      '0 1 0-6 0Z',
    );
    final stacked = solid(
      'M2 2h20v20H2ZM9 7a3 3 0 1 0 6 0 3 3 0 1 0-6 0ZM9 17a3 3 0 1 0 6 0 3 3 0 '
      '1 0-6 0Z',
    );
    final one = solid('M2 2h20v20H2ZM9 12a3 3 0 1 0 6 0 3 3 0 1 0-6 0Z');
    const window = math.pi * 3 * 3 * 16; // in pixels, at four to the unit

    testWidgets('windows slide to windows and stay open on the way', (
      tester,
    ) async {
      const whole = 80.0 * 80;
      for (var i = 1; i < 8; i++) {
        final ink = await inkOf(tester, shape(beside, stacked, i / 8));
        expect(ink.amount, closeTo(whole - 2 * window, 40), reason: '$i/8');
      }
    });

    testWidgets('a window opens where there was none', (tester) async {
      var before = double.infinity;
      for (final t in <double>[0, 0.25, 0.5, 0.75, 1]) {
        final ink = await inkOf(tester, shape(one, stacked, t));
        expect(ink.amount, lessThan(before));
        before = ink.amount;
      }
    });

    testWidgets('one with no counterpart grows out of its own middle', (
      tester,
    ) async {
      final single = solid('M3 3h6v6H3Z');
      final pair = solid('M3 3h6v6H3ZM15 15h6v6h-6Z');
      final g = ShapeMorphGeometry.build(single, pair, const ShapeMorphSpec());
      expect(g.enters, hasLength(1));
      final half = await inkOf(tester, shape(single, pair, 0.8));
      expect(half.at(72, 72), greaterThan(0.3), reason: 'its middle');
      expect(half.at(61, 61), 0, reason: 'its corner is not there yet');
      // And the same way back.
      final back = await inkOf(tester, shape(pair, single, 0.2));
      expect(back.at(72, 72), greaterThan(0.3));
      expect(back.at(61, 61), 0);
    });
  });

  test('every setting counts when specs are compared', () {
    ShapeMorphSpec paired(double x) => ShapeMorphSpec(
      pairs: <(Offset, Offset)>[(Offset(x, 2), const Offset(3, 4))],
    );
    expect(paired(1), paired(1));
    expect(paired(1).hashCode, paired(1).hashCode);
    final all = <ShapeMorphSpec>{
      const ShapeMorphSpec(),
      paired(1),
      paired(2),
      const ShapeMorphSpec(autoPair: false),
      const ShapeMorphSpec(samples: 9),
      const ShapeMorphSpec(stillTolerance: 9),
      const ShapeMorphSpec(outShare: 0.9),
      const ShapeMorphSpec(inStart: 0.9),
      const ShapeMorphSpec(stagger: 0.9),
      const ShapeMorphSpec(exitFadeStart: 0.9),
      const ShapeMorphSpec(curve: Curves.linear),
      const ShapeMorphSpec(colorCurve: Curves.linear),
    };
    expect(all, hasLength(12));
  });

  group('choosing what becomes what', () {
    test('a menu gives up its middle bar to become a cross', () {
      final menu = icons['menu']!;
      final g = ShapeMorphGeometry.build(
        menu,
        icons['close']!,
        const ShapeMorphSpec(),
      );
      expect(g.exits, [menu.pieces[1]]);
      expect(g.pairs, hasLength(2));
      // And gets it back again.
      final back = ShapeMorphGeometry.build(
        icons['close']!,
        menu,
        const ShapeMorphSpec(),
      );
      expect(back.enters, [menu.pieces[1]]);
    });

    test('like becomes like: the head of an arrow, not its shaft', () {
      final arrow = lines('M5 12h14M12 5l7 7-7 7');
      final g = ShapeMorphGeometry.build(
        arrow,
        lines('M9 18l6-6-6-6'),
        const ShapeMorphSpec(),
      );
      expect(g.pairs.single.source, same(arrow.pieces[1]));
    });

    test('rings are matched up wherever they were started', () {
      final a = lines('M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12Z');
      final b = lines('M12 21A9 9 0 1 1 12 3A9 9 0 1 1 12 21Z');
      // The same circle, so it holds still…
      final same = ShapeMorphGeometry.build(a, b, const ShapeMorphSpec());
      expect(same.still, hasLength(1));
      // …and one of another size grows evenly, without wringing.
      final c = lines('M12 16A4 4 0 1 1 12 8A4 4 0 1 1 12 16Z');
      final g = ShapeMorphGeometry.build(a, c, const ShapeMorphSpec());
      final pair = g.pairs.single;
      for (var i = 0; i < pair.from.length; i++) {
        final x = pair.from[i] - const Offset(12, 12);
        final y = pair.to[i] - const Offset(12, 12);
        final cos = (x.dx * y.dx + x.dy * y.dy) / (x.distance * y.distance);
        expect(cos, greaterThan(0.98), reason: 'point $i turned');
      }
    });

    test('a ring without its z is still a ring', () {
      final a = lines('M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0');
      expect(a.contours.single.isClosed, isTrue);
    });
  });

  group('a crossed-out icon', () {
    // A bell-ish outline, and the same with a gap for the slash across it.
    final on = lines('M6 17V9a6 6 0 0 1 12 0v8zM10 21h4');
    final off = lines(
      'M6 17V9a6 6 0 0 1 .5-2.4M9 3.8a6 6 0 0 1 9 5.2v4M14 17H6M10 21h4'
      'M3 3l18 18',
    );

    test('is the same outline with gaps, and a stroke that arrives', () {
      final g = ShapeMorphGeometry.build(on, off, const ShapeMorphSpec());
      expect(g.still, hasLength(1), reason: 'the clapper');
      expect(g.gaps, hasLength(1));
      expect(g.gaps.single.opens, isTrue);
      expect(g.gaps.single.parts, hasLength(3));
      expect(g.pairs, isEmpty);
      expect(g.enters.single.length, closeTo(18 * math.sqrt2, 1e-6));

      final back = ShapeMorphGeometry.build(off, on, const ShapeMorphSpec());
      expect(back.gaps.single.opens, isFalse);
      expect(back.exits, hasLength(1));
    });

    testWidgets('never moves while the gaps open', (tester) async {
      final before = await inkOf(tester, still(on));
      for (var i = 0; i <= 4; i++) {
        // Before the slash sets out, whatever is on screen was there already.
        final ink = await inkOf(tester, shape(on, off, i / 10));
        for (var y = 0; y < 96; y++) {
          for (var x = 0; x < 96; x++) {
            expect(ink.at(x, y), lessThanOrEqualTo(before.at(x, y) + 0.35));
          }
        }
      }
    });

    testWidgets('closes its gaps on the way back', (tester) async {
      // Without the slash, so that the outline is all there is to see.
      final broken = lines(
        'M6 17V9a6 6 0 0 1 .5-2.4M9 3.8a6 6 0 0 1 9 5.2v4M14 17H6M10 21h4',
      );
      final whole = (await inkOf(tester, still(on))).amount;
      var before = 0.0;
      for (final t in <double>[0, 0.4, 0.55, 0.7, 0.85, 1]) {
        final ink = await inkOf(tester, shape(broken, on, t));
        expect(ink.amount, greaterThanOrEqualTo(before - 1e-6));
        before = ink.amount;
      }
      expect(before, closeTo(whole, 1));
    });

    testWidgets('holds together across the place a ring was started', (
      tester,
    ) async {
      // The ring starts at three o'clock, and what is left of it runs over that.
      final ring = lines('M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12Z');
      final arc = lines('M12 3A9 9 0 0 1 12 21');
      final g = ShapeMorphGeometry.build(ring, arc, const ShapeMorphSpec());
      expect(g.gaps, hasLength(1));
      for (final t in <double>[0, 0.3, 0.6, 1]) {
        final ink = await inkOf(tester, shape(ring, arc, t));
        expect(ink.at(84, 48), 1, reason: 'no seam at $t');
      }
      final open = await inkOf(tester, shape(ring, arc, 0.999));
      final done = await inkOf(tester, still(arc));
      expect(open.differenceFrom(done), lessThan(0.01));
    });

    test('a line that merely crosses another is not a part of it', () {
      final g = ShapeMorphGeometry.build(
        lines('M4 12h16'),
        lines('M12 4v16'),
        const ShapeMorphSpec(),
      );
      expect(g.gaps, isEmpty);
    });
  });
}
