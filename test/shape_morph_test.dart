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

    testWidgets('one that is only nearly the same eases over', (tester) async {
      // A frame that another set draws a hair larger, and with a thinner wall.
      const regular =
          '<svg viewBox="0 0 24 24"><path fill="red" fill-rule="evenodd" '
          'd="M3 3h18v18H3zM5 5h14v14H5z"/></svg>';
      const light =
          '<svg viewBox="0 0 24 24"><path fill="red" fill-rule="evenodd" '
          'd="M2.9 2.9h18.2v18.2H2.9zM4.85 4.85h14.3v14.3H4.85z"/></svg>';
      final a = IconGeometry.parse(regular), b = IconGeometry.parse(light);
      const spec = ShapeMorphSpec();
      final g = ShapeMorphGeometry.build(a, b, spec);
      expect(g.still, b.pieces);
      expect(g.pairs, isEmpty);
      Future<Ink> at(double t, {Color? chrome}) => inkOf(
        tester,
        ShapeMorphPainter(
          geometry: g,
          animation: AlwaysStoppedAnimation<double>(t),
          color: black,
          chromeColor: chrome,
        ),
        px: 240,
      );
      final from = await inkOf(tester, still(a), px: 240);
      final to = await inkOf(tester, still(b), px: 240);
      expect(from.differenceFrom(to), greaterThan(0.05));
      expect((await at(1e-6)).differenceFrom(from), lessThan(0.01));
      expect((await at(1 - 1e-6)).differenceFrom(to), lessThan(0.01));
      final half = await at(0.15);
      expect(half.differenceFrom(from), greaterThan(0.02));
      expect(half.differenceFrom(to), greaterThan(0.02));
      // It counts as holding still for its colour, too.
      final clear = await at(1e-6, chrome: const Color(0x00000000));
      expect(clear.amount, lessThan(1));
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

  IconGeometry solid(String d, {String rule = 'evenodd'}) => IconGeometry.parse(
    '<svg viewBox="0 0 24 24"><path fill="red" fill-rule="$rule" d="$d"/></svg>',
  );

  const linear = ShapeMorphSpec(curve: Curves.linear);
  CustomPainter shape(
    IconGeometry from,
    IconGeometry to,
    double t, {
    ShapeMorphSpec spec = linear,
    Color color = black,
    Color? chrome,
  }) => ShapeMorphPainter(
    geometry: ShapeMorphGeometry.build(from, to, spec),
    spec: spec,
    animation: AlwaysStoppedAnimation<double>(t),
    color: color,
    chromeColor: chrome,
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

    testWidgets('lands cleanly however stiff the spring', (tester) async {
      // A handle that shrinks into its own end point is, a hair before that, a
      // rounding error that may point anywhere.
      final round = lines('M4 12a8 8 0 0 1 16 0v6H4z');
      final straight = lines('M4 4C4 4 20 4 20 4C20 4 20 20 20 20L4 20z');
      for (final omega in const [20.0, 30.0, 60.0]) {
        final spec = ShapeMorphSpec(curve: IconicSpringCurve(omega: omega));
        for (final (a, b) in [(round, straight), (straight, round)]) {
          final there = await inkOf(tester, still(b));
          for (var i = 0; i <= 60; i++) {
            final t = i / 60;
            if (1 - spec.curve.transform(t) > 1e-3) continue;
            final ink = await inkOf(
              tester,
              ShapeMorphPainter(
                geometry: ShapeMorphGeometry.build(a, b, spec),
                animation: AlwaysStoppedAnimation<double>(t),
                color: black,
                spec: spec,
              ),
            );
            expect(ink.differenceFrom(there), lessThan(0.02), reason: '$t');
          }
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

    testWidgets('and shows no dot before it does', (tester) async {
      // From a line to a solid with two slots in it. The line is still at its
      // full weight, and slots not yet open must not be drawn in it.
      final bar = lines('M4 12h16');
      final slotted = solid('M2 2h20v20H2ZM8 8h8v2H8ZM8 14h8v2H8Z');
      final before = (await inkOf(tester, still(bar))).amount;
      final first = (await inkOf(tester, shape(bar, slotted, 0.001))).amount;
      expect(first / before, closeTo(1, 0.03));
    });

    testWidgets('a window goes along with the wall around it', (tester) async {
      // A frame shrinks into its corner, or grows out of it. Half way the wall is
      // as thick as ever, all the way round.
      final frame = solid('M2 2h20v20H2ZM4 4h16v16H4Z');
      final block = solid('M2 18h4v4H2Z');
      for (final (a, b) in [(frame, block), (block, frame)]) {
        final half = await inkOf(tester, shape(a, b, 0.5));
        expect(half.at(8 * 4, 16 * 4), 0);
        for (final (x, y) in const [(3, 16), (13, 16), (8, 11), (8, 21)]) {
          expect(half.at(x * 4, y * 4), 1, reason: '$x, $y');
        }
      }
    });

    testWidgets('a window never turns into ink', (tester) async {
      // Not where it lies over another.
      final two = solid('M1 1h22v22H1ZM6 10h4v4H6ZM14 10h4v4h-4Z');
      final other = solid('M1 1h22v22H1ZM7 7h10v10H7ZM11 19h2v2h-2Z');
      final half = await inkOf(tester, shape(two, other, 0.5));
      expect(half.at(13 * 4, 15 * 4), 0);
      // And not where the shape has withdrawn from around it.
      final square = solid('M2 2h20v20H2ZM10 10h4v4h-4Z');
      final corner = solid('M2 2h4v16h16v4H2Z');
      for (final painter in [
        shape(square, corner, 0.7),
        shape(corner, square, 0.3),
      ]) {
        final ink = await inkOf(tester, painter);
        expect(ink.at(12 * 4, 12 * 4), 0);
        expect(ink.at(3 * 4, 12 * 4), 1);
      }
      // It fades as one with the rest.
      const grey = Color(0x80000000);
      final whole = await inkOf(tester, shape(square, corner, 0.7));
      final faded = await inkOf(
        tester,
        shape(square, corner, 0.7, color: grey),
      );
      expect(faded.amount / whole.amount, closeTo(grey.a, 0.01));
      expect(faded.darkest, closeTo(grey.a, 0.01));
    });

    testWidgets('a corner of the wall that reaches into a window is no window', (
      tester,
    ) async {
      // A wall with a slot in it, from below, and a window. They change places, and
      // meet on the way.
      const slotted = 'M2 2h20v20h-4v-6h-1v6h-15z';
      const cleft = 'M2 2h20v20h-13v-12h-1v12h-6z';
      const spec = ShapeMorphSpec(
        curve: Curves.linear,
        pairs: [(Offset(12, 12), Offset(12, 12))],
      );
      Future<Ink> between(String a, String b, double t) => inkOf(
        tester,
        ShapeMorphPainter(
          geometry: ShapeMorphGeometry.build(solid(a), solid(b), spec),
          spec: spec,
          animation: AlwaysStoppedAnimation<double>(t),
          color: black,
        ),
      );
      for (var i = 1; i < 10; i++) {
        final wall = await between(slotted, cleft, i / 10);
        final both = await between(
          '${slotted}M5 8h13v4h-13z',
          '${cleft}M14 5h4v14h-4z',
          i / 10,
        );
        // A window only ever takes ink away.
        var more = 0.0;
        for (var y = 0; y < 96; y++) {
          for (var x = 0; x < 96; x++) {
            more += math.max(0, both.at(x, y) - wall.at(x, y));
          }
        }
        expect(more, lessThan(0.5), reason: 'at $i');
        expect(both.amount, lessThan(wall.amount - 400));
      }
    });

    testWidgets('put together from strips, one keeps them together', (
      tester,
    ) async {
      // A frame of four strips lying across each other, and other things that it
      // may turn into: a sheet that covers it, and one that does not.
      final strips = solid(
        'M4 4h2v16h-2zM4 4h16v2h-16zM18 4h2v16h-2zM4 18h16v2h-16z',
        rule: 'nonzero',
      );
      final sheet = solid('M4 4h16v16h-16z');
      final other = solid('M9 2h13v13h-13z');
      const room = Size.square(240); // two and a half times as wide as it is
      for (final (a, b) in [
        (strips, sheet),
        (sheet, strips),
        (strips, other),
        (other, strips),
      ]) {
        for (var i = 1; i < 10; i++) {
          final ink = await inkOf(
            tester,
            Drawing((canvas) {
              canvas
                ..scale(0.4)
                ..translate(18, 18);
              shape(a, b, i / 10).paint(canvas, const Size.square(24));
            }),
            size: room,
          );
          // The whole of either is between 2 and 22, plus 18, at four to the unit.
          final box = ink.bounds;
          expect(box.left, greaterThan(78), reason: '$i');
          expect(box.top, greaterThan(78), reason: '$i');
          expect(box.right, lessThan(162), reason: '$i');
          expect(box.bottom, lessThan(162), reason: '$i');
        }
      }
      // And under the sheet it stays where it is while that comes up.
      final g = ShapeMorphGeometry.build(strips, sheet, linear);
      expect(g.pairs.single.target, sheet.pieces.single);
      final frame = await inkOf(tester, still(strips));
      for (final painter in [
        shape(strips, sheet, 0.35),
        shape(sheet, strips, 0.65),
      ]) {
        final ink = await inkOf(tester, painter);
        expect(ink.at(48, 48), closeTo(0.5, 0.01));
        for (var x = 0; x < 96; x++) {
          if (frame.at(x, 48) == 1) expect(ink.at(x, 48), 1);
        }
      }
    });

    testWidgets('a window that has closed stays closed', (tester) async {
      final ring = icons['ring']!;
      final disc = solid('M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Z');
      for (final curve in const <Curve>[
        Curves.easeOutBack,
        Curves.easeInBack,
        IconicSpringCurve(velocity: 12), // which goes too far, and comes back
      ]) {
        final spec = ShapeMorphSpec(curve: curve);
        var beyond = 0;
        for (var i = 1; i < 40; i++) {
          final t = i / 40, at = curve.transform(t);
          if (at > 0 && at < 1) continue;
          beyond++;
          final there = at <= 0 ? shape(disc, ring, t, spec: spec) : null;
          final ink = await inkOf(
            tester,
            there ?? shape(ring, disc, t, spec: spec),
          );
          expect(ink.at(48, 48), 1, reason: '$curve at $t');
        }
        expect(beyond, greaterThan(3));
      }
    });

    testWidgets('of several outlines stay solid where they overlap', (
      tester,
    ) async {
      for (final rule in ['nonzero', 'evenodd']) {
        final discs = IconGeometry.parse(
          '<svg viewBox="0 0 24 24"><path fill="red" fill-rule="$rule" '
          'd="M9 7a5 5 0 1 0 0 10a5 5 0 1 0 0-10ZM15 7a5 5 0 1 0 0 10a5 5 0 1 0 '
          '0-10Z"/></svg>',
        );
        final whole = await inkOf(tester, still(discs));
        final to = icons['heartSolid']!;
        for (final painter in [
          shape(discs, to, 0.001),
          shape(to, discs, 0.999),
        ]) {
          final ink = await inkOf(tester, painter);
          expect(ink.differenceFrom(whole), lessThan(0.02), reason: rule);
        }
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

  group('what is the same but for a detail', () {
    IconGeometry solid(String d, {String rule = 'evenodd'}) =>
        IconGeometry.parse(
          '<svg viewBox="0 0 24 24"><path fill="red" fill-rule="$rule" '
          'd="$d"/></svg>',
        );
    IconGeometry lines(String d) => IconGeometry.parse(
      '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
      'stroke-linecap="round" stroke-linejoin="round"><path d="$d"/></svg>',
    );
    const linear = ShapeMorphSpec(curve: Curves.linear);
    ShapeMorphPainter shape(
      IconGeometry a,
      IconGeometry b,
      double t, {
      Color color = black,
    }) => ShapeMorphPainter(
      geometry: ShapeMorphGeometry.build(a, b, linear),
      spec: linear,
      animation: AlwaysStoppedAnimation<double>(t),
      color: color,
    );

    /// Watches [a] become [b], and that back again. What both have stays all the
    /// while, and there is nothing where neither has anything.
    Future<void> watch(
      WidgetTester tester,
      IconGeometry a,
      IconGeometry b, {
      Color color = black,
    }) async {
      for (final (from, to) in [(a, b), (b, a)]) {
        final first = await inkOf(tester, still(from, color: color));
        final last = await inkOf(tester, still(to, color: color));
        for (var i = 1; i < 20; i++) {
          final now = await inkOf(
            tester,
            shape(from, to, i / 20, color: color),
          );
          var missing = 0.0, stray = 0.0;
          for (var y = 0; y < 96; y++) {
            for (var x = 0; x < 96; x++) {
              final p = first.at(x, y), q = last.at(x, y), r = now.at(x, y);
              missing += math.max(0, math.min(p, q) - r);
              stray += math.max(0, r - math.max(p, q));
            }
          }
          final all = math.max(first.amount, last.amount);
          expect(missing / all, lessThan(0.01), reason: 'missing at $i');
          expect(stray / all, lessThan(0.01), reason: 'stray at $i');
        }
      }
    }

    final locked = solid(
      'M5 10h2v-3a5 5 0 0 1 10 0v3h2v11h-14zM9 10h6v-3a3 3 0 0 0-6 0z',
    );
    final open = solid(
      'M5 10h2v-3a5 5 0 0 1 10 0h-2a3 3 0 0 0-6 0v3h10v11h-14z',
    );

    testWidgets('a padlock opens, and nothing else about it changes', (
      tester,
    ) async {
      await watch(tester, locked, open);
      // The bit of the shackle that goes does so evenly.
      for (final t in const [0.25, 0.5, 0.75]) {
        final ink = await inkOf(tester, shape(locked, open, t));
        expect(ink.at(16 * 4, 34), closeTo(1 - t, 0.02));
      }
    });

    testWidgets('and does in translucent ink, too', (tester) async {
      await watch(tester, locked, open, color: const Color(0x80000000));
    });

    testWidgets('a slash cuts through a solid', (tester) async {
      final sheet = solid('M4 4h16v16h-16z');
      // With the bar as a part of its own, and as one with what is left of it.
      final cut = solid('M4 4h5v16h-5zM15 4h5v16h-5zM11 1h2v22h-2z');
      final joined = solid('M4 4h7v-3h2v22h-2v-3h-7zM15 4h5v16h-5z');
      await watch(tester, sheet, cut);
      await watch(tester, sheet, joined);
    });

    testWidgets('an outline drawn as a solid is cut the same way', (
      tester,
    ) async {
      final frame = solid('M3 3h18v18h-18zM5 5h14v14h-14z');
      // Two halves of a frame, each an angle, and no ring any more.
      final cut = solid(
        'M3 3h15v2h-13v13h-2zM21 6v15h-15v-2h13v-13z'
        'M7 18l11-11l-1-1l-11 11z',
      );
      await watch(tester, frame, cut);
    });

    testWidgets('two frames become the one around both', (tester) async {
      // They share no more than their outer edges, but there is nothing between
      // two rings and one either.
      final pause = solid(
        'M5 4h5v16h-5zM6.5 5.5v13h2v-13zM14 4h5v16h-5zM15.5 5.5v13h2v-13z',
      );
      final stop = solid('M5 4h14v16h-14zM6.5 5.5v13h11v-13z');
      final g = ShapeMorphGeometry.build(pause, stop, linear);
      expect(g.pairs, hasLength(2));
      expect(g.pairs.map((pair) => pair.target).toSet(), stop.pieces.toSet());
      await watch(tester, pause, stop);
    });

    testWidgets('the compartments of a frame are filled in', (tester) async {
      final window = lines('M4 4h16v16h-16zM12 4v16M4 12h16');
      final panes = solid(
        'M3 3h8v8h-8zM13 3h8v8h-8zM3 13h8v8h-8zM13 13h8v8h-8z',
      );
      for (final (a, b) in [(window, panes), (panes, window)]) {
        final g = ShapeMorphGeometry.build(a, b, linear);
        expect(g.exits.length + g.enters.length, lessThan(3));
        for (final t in const [0.2, 0.5, 0.8]) {
          final ink = await inkOf(tester, shape(a, b, t));
          // The frame around them stays, wherever a pane has a corner.
          for (final (x, y) in const [(4, 4), (20, 4), (4, 20), (20, 20)]) {
            expect(ink.at(4 * x, 4 * y), closeTo(1, 0.01), reason: '$t');
          }
          // Each of them is as far as the others.
          final pane = ink.at(4 * 7, 4 * 7);
          expect(pane, inExclusiveRange(0.05, 0.99));
          for (final (x, y) in const [(17, 7), (7, 17), (17, 17)]) {
            expect(ink.at(4 * x, 4 * y), closeTo(pane, 0.01));
          }
        }
      }
    });

    testWidgets('a mark takes the place of another beside it', (tester) async {
      final plus = solid('M2 2h12v12h-12zM18 14h2v3h3v2h-3v3h-2v-3h-3v-2h3z');
      final minus = solid('M2 2h12v12h-12zM15 17h8v2h-8z');
      final g = ShapeMorphGeometry.build(plus, minus, linear);
      expect(g.still, hasLength(1));
      expect(g.pairs, hasLength(1));
    });

    testWidgets('but a knob slides to where it goes', (tester) async {
      IconGeometry toggle(int x) => solid(
        'M7 6h10a6 6 0 0 1 0 12h-10a6 6 0 0 1 0-12z'
        'M$x 9a3 3 0 1 0 0 6a3 3 0 1 0 0-6z',
      );
      final ink = await inkOf(tester, shape(toggle(7), toggle(17), 0.5));
      expect(ink.at(48, 48), 0);
      expect(ink.at(7 * 4, 48), 1);
      expect(ink.at(17 * 4, 48), 1);
    });

    testWidgets('and an arrow turns round', (tester) async {
      final right = solid('M3 11h12v-5l6 6l-6 6v-5h-12z');
      final left = solid('M21 11h-12v-5l-6 6l6 6v-5h12z');
      final ink = await inkOf(tester, shape(right, left, 0.5));
      expect(ink.at(62, 30), 0, reason: 'its head has set off');
      expect(ink.at(12 * 4, 48), 1);
    });

    testWidgets('a line may be drawn smaller where it is interrupted', (
      tester,
    ) async {
      final whole = lines(
        'M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-14a2 2 0 0 '
        '1-2-2v-14a2 2 0 0 1 2-2z',
      );
      final cut = lines(
        'M8 4h10a2 2 0 0 1 2 2v10M19.4 19.4a2 2 0 0 1-1.4.6h-12a2 2 0 0 '
        '1-2-2v-12c0-.55.22-1.05.59-1.41M3 3l18 18',
      );
      for (final (a, b) in [(whole, cut), (cut, whole)]) {
        final g = ShapeMorphGeometry.build(a, b, linear);
        expect(g.gaps.single.parts, hasLength(2));
        expect(g.gaps.single.opens, a == whole);
        expect(g.pairs, isEmpty);
      }
    });

    testWidgets('or have become a stretch of another', (tester) async {
      // A flag and its pole. What is left of the pole goes on along the hem.
      final flag = lines('M5 21v-18h14v12h-14');
      final cut = lines('M5 21v-14M10 3h9v9M12 15h-7M3 3l18 18');
      final joined = lines('M5 21v-6h7M5 11v-4M10 3h9v9M3 3l18 18');
      for (final to in [cut, joined]) {
        final first = await inkOf(tester, still(flag));
        final last = await inkOf(tester, still(to));
        for (final (a, b) in [(flag, to), (to, flag)]) {
          for (var i = 1; i < 20; i++) {
            final ink = await inkOf(tester, shape(a, b, i / 20));
            for (final (x, y) in const [
              (5, 18),
              (5, 9),
              (14, 3),
              (19, 9),
              (8, 15),
            ]) {
              expect(first.at(4 * x, 4 * y), 1);
              expect(last.at(4 * x, 4 * y), 1);
              expect(
                ink.at(4 * x, 4 * y),
                greaterThan(0.99),
                reason: '$x $y $i',
              );
            }
          }
        }
      }
    });

    testWidgets('a ring put together from arcs shows no joints', (
      tester,
    ) async {
      // As some sets have it: four strips in one path, side by side. Where the joints
      // run across the pixels, they would show if each strip were drawn on its own.
      final ring = solid(
        'M18.364 5.636a9 9 0 0 1 0 12.728l-1.414-1.414a7 7 0 0 0 0-9.9z'
        'M18.364 18.364a9 9 0 0 1-12.728 0l1.414-1.414a7 7 0 0 0 9.9 0z'
        'M5.636 18.364a9 9 0 0 1 0-12.728l1.414 1.414a7 7 0 0 0 0 9.9z'
        'M5.636 5.636a9 9 0 0 1 12.728 0l-1.414 1.414a7 7 0 0 0-9.9 0z',
        rule: 'nonzero',
      );
      final disc = solid('M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18zM11 7v10h2v-10z');
      expect(ring.pieces.length, greaterThan(1));
      await watch(tester, ring, disc);
      for (final (a, b) in [(ring, disc), (disc, ring)]) {
        for (var i = 0; i <= 10; i++) {
          final ink = await inkOf(tester, shape(a, b, i / 10));
          for (var k = 0; k < 72; k++) {
            final angle = k * math.pi / 36;
            final x = 48 + 32 * math.cos(angle), y = 48 + 32 * math.sin(angle);
            expect(
              ink.at(x.floor(), y.floor()),
              greaterThan(0.99),
              reason: 'at $i, ${5 * k} degrees round',
            );
          }
        }
      }
    });
  });

  testWidgets('icons that differ in nothing but the pen still change', (
    tester,
  ) async {
    IconGeometry chevron(String cap, String join) => IconGeometry.parse(
      '<svg viewBox="0 0 24 24"><path d="M6 9l6 6 6-6" fill="none" stroke="red" '
      'stroke-width="4" stroke-linecap="$cap" stroke-linejoin="$join"/></svg>',
    );
    final soft = chevron('round', 'round'), sharp = chevron('square', 'miter');
    final g = ShapeMorphGeometry.build(soft, sharp, const ShapeMorphSpec());
    expect(g.still, isEmpty);
    for (final (t, icon) in [(0.0, soft), (1.0, sharp)]) {
      final ink = await inkOf(tester, shape(soft, sharp, t));
      expect(ink.differenceFrom(await inkOf(tester, still(icon))), 0);
    }
    // There is nothing between the two, and yet it is not one and then the other.
    final jump = await worstJump(tester, (t) => shape(soft, sharp, t));
    expect(jump, lessThan(0.005));
  });

  testWidgets('two colours meet the still icon at both ends as well', (
    tester,
  ) async {
    // What holds still has a colour of its own here, so the ends are put together
    // from parts, the outline with its gap among them.
    final whole = lines('M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18');
    final cut = lines('M20.5 9a9 9 0 1 1-6-5.6M12 8v8');
    final g = ShapeMorphGeometry.build(whole, cut, const ShapeMorphSpec());
    expect(g.gaps, isNotEmpty);
    for (final (t, icon) in [(0.0, whole), (1.0, cut)]) {
      final ink = await inkOf(
        tester,
        ShapeMorphPainter(
          geometry: g,
          animation: AlwaysStoppedAnimation<double>(t),
          color: black,
          chromeColor: const Color(0xFF223344),
        ),
      );
      expect(
        ink.differenceFrom(await inkOf(tester, still(icon))),
        lessThan(0.01),
      );
    }
  });

  test('a morph is worked out once for two icons and a spec', () {
    final a = icons['menu']!, b = icons['close']!;
    final first = ShapeMorphGeometry.build(a, b, const ShapeMorphSpec());
    ShapeMorphGeometry again({double stagger = 0.08}) =>
        ShapeMorphGeometry.build(a, b, ShapeMorphSpec(stagger: stagger));
    expect(again(), same(first));
    expect(again(stagger: 0.1), isNot(same(first)));
    final fresh = IconGeometry.parse(Icons.close);
    expect(
      ShapeMorphGeometry.build(a, fresh, const ShapeMorphSpec()).to,
      same(fresh),
    );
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

    test('is not weighed up for ever', () {
      // A field of dashes, and a solid with as many windows.
      Iterable<String> field(int n, String one) sync* {
        for (var i = 0; i < n; i++) {
          yield 'M${2 + i % 40 / 2} ${2 + i ~/ 40 / 2}$one';
        }
      }

      final clock = Stopwatch()..start();
      final dashes = ShapeMorphGeometry.build(
        lines(field(1600, 'h.2').join()),
        lines(field(1200, 'v.2').join()),
        const ShapeMorphSpec(),
      );
      expect((dashes.pairs.length, dashes.exits.length), (1200, 400));
      final windows = ShapeMorphGeometry.build(
        solid('M1 1h22v22H1z${field(900, 'h.2v.2h-.2z').join()}'),
        solid('M1 1h22v22H1z${field(800, 'v.3h.3v-.3z').join()}'),
        const ShapeMorphSpec(),
      );
      expect(windows.pairs, hasLength(1));
      expect(clock.elapsedMilliseconds, lessThan(3000));
    });

    test('a ring without its z is still a ring', () {
      final a = lines('M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0');
      expect(a.contours.single.isClosed, isTrue);
    });
  });

  group('a line that becomes a solid', () {
    // A tick, and the silhouette of that very tick.
    final tick = IconGeometry.parse(
      '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="1.5" '
      'stroke-linecap="round" stroke-linejoin="round">'
      '<path d="m4.5 12.75 6 6 9-13.5"/></svg>',
    );
    IconGeometry tickSolid({double up = 0}) => IconGeometry.parse(
      '<svg viewBox="0 0 24 24"><path fill="red" fill-rule="evenodd" '
      'transform="translate(0 ${-up})" d="M19.916 4.626a.75.75 0 0 1 .208 '
      '1.04l-9 13.5a.75.75 0 0 1-1.154.114l-6-6a.75.75 0 0 1 1.06-1.06l5.353 '
      '5.353 8.493-12.74a.75.75 0 0 1 1.04-.207Z"/></svg>',
    );

    /// The two of them from one to the other and back, at every moment.
    Future<void> watch(
      WidgetTester tester,
      IconGeometry a,
      IconGeometry b,
      void Function(double t, Ink ink) look,
    ) async {
      for (var i = 0; i <= 10; i++) {
        look(i / 10, await inkOf(tester, shape(a, b, i / 10)));
        look(i / 10, await inkOf(tester, shape(b, a, 1 - i / 10)));
      }
    }

    testWidgets('does not move where that is the same drawing', (tester) async {
      // A cross of two lines, and as a single shape.
      final lines = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2">'
        '<path d="M12 4v16M4 12h16"/></svg>',
      );
      final cross = solid('M11 4h2v7h7v2h-7v7h-2v-7H4v-2h7Z');
      final g = ShapeMorphGeometry.build(lines, cross, linear);
      expect(g.pairs.map((p) => p.source), lines.pieces);
      expect(g.pairs.map((p) => p.target), [
        cross.pieces.single,
        cross.pieces.single,
      ]);
      expect((g.exits.length, g.enters.length), (0, 0));
      expect(g.pairs.first.from.first, const Offset(12, 4));
      // Nor where a file has some of it twice.
      final twice = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2">'
        '<path d="M12 4v16M4 12h16"/><path d="M12 4v16"/></svg>',
      );
      for (final (a, b) in [
        (lines, cross),
        (twice, cross),
        (tick, tickSolid()),
      ]) {
        final there = await inkOf(tester, still(a));
        final apart = there.differenceFrom(await inkOf(tester, still(b)));
        expect(apart, lessThan(0.05));
        await watch(tester, a, b, (t, ink) {
          expect(ink.differenceFrom(there), lessThan(apart + 0.02));
        });
      }
    });

    testWidgets('holds still while the rest of that comes up around it', (
      tester,
    ) async {
      // A calendar, and the same with its head filled in.
      final calendar = lines('M4 5h16v15H4zM4 10h16');
      for (final rule in ['evenodd', 'nonzero']) {
        final full = solid('M3 4h18v17H3ZM5 11v8h14v-8Z', rule: rule);
        final before = await inkOf(tester, still(calendar));
        var head = 0.0;
        await watch(tester, calendar, full, (t, ink) {
          for (var y = 0; y < 96; y++) {
            for (var x = 0; x < 96; x++) {
              if (before.at(x, y) == 1) expect(ink.at(x, y), 1, reason: '$t');
            }
          }
          expect(ink.at(48, 60), 0, reason: 'its page, at $t');
          expect(ink.at(48, 30), greaterThanOrEqualTo(head - 1e-6));
          head = ink.at(48, 30);
        });
        expect(head, 1);
      }
    });

    testWidgets('turns into it where it only happens to lie in it', (
      tester,
    ) async {
      final sheet = solid('M2 2h20v20H2Z');
      final menu = icons['menu']!;
      final g = ShapeMorphGeometry.build(menu, sheet, linear);
      expect((g.pairs.length, g.exits.length), (1, 2));
      // One ring follows some of the edge, but is another shape.
      final ring = lines('M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18z');
      for (final (icon, t) in [(menu, 0.5), (ring, 0.3)]) {
        final ink = await inkOf(tester, shape(icon, sheet, t));
        expect(ink.at(10, 10), 0, reason: 'its corner is not there yet');
      }
      // And a shade of the whole is not the whole.
      final tinted = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill="red" opacity=".3" '
        'd="M2 2h20v20H2Z"/></svg>',
      );
      final frame = lines('M3 3h18v18H3z');
      final half = await inkOf(tester, shape(frame, tinted, 0.5));
      expect(half.at(12, 48), lessThan(1));
    });

    testWidgets('swells, if that is as thin, and floods nothing', (
      tester,
    ) async {
      const up = 4.0;
      await watch(tester, tick, tickSolid(up: up), (t, ink) {
        // Between its legs, well clear of both.
        expect(ink.at(44, ((13 - up * t) * 4).round()), 0, reason: '$t');
      });
      final ring = lines('M12 4a8 8 0 1 0 0 16a8 8 0 1 0 0-16z');
      final small = solid(
        'M8 3a5 5 0 1 0 0 10a5 5 0 1 0 0-10ZM8 5a3 3 0 1 0 0 6a3 3 0 1 0 0-6Z',
      );
      for (final loop in [
        ring,
        lines('M12 4a8 8 0 1 1 0 16a8 8 0 1 1 0-16z'),
      ]) {
        await watch(tester, loop, small, (t, ink) {
          final middle = ((12 - 4 * t) * 4).round();
          expect(ink.at(middle, middle), 0, reason: '$t');
        });
      }
    });

    testWidgets('keeps its height as it widens into a bar', (tester) async {
      final pause = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="1.5" '
        'stroke-linecap="round" stroke-linejoin="round">'
        '<path d="M15.75 5.25v13.5m-7.5-13.5v13.5"/></svg>',
      );
      final bars = solid(
        'M6.75 5.25a.75.75 0 0 1 .75-.75h1.5a.75.75 0 0 1 .75.75v13.5a.75.75 0 0 '
        '1-.75.75h-1.5a.75.75 0 0 1-.75-.75ZM14.25 5.25a.75.75 0 0 1 '
        '.75-.75h1.5a.75.75 0 0 1 .75.75v13.5a.75.75 0 0 1-.75.75h-1.5a.75.75 0 0 '
        '1-.75-.75Z',
      );
      final height = (await inkOf(tester, still(pause))).bounds.height;
      await watch(tester, pause, bars, (t, ink) {
        expect(ink.bounds.height, closeTo(height, 2), reason: '$t');
      });
    });

    testWidgets('sprouts no corners', (tester) async {
      IconGeometry bar(String cap) => IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="3">'
        '<path stroke-linecap="$cap" d="M6 5v14"/></svg>',
      );
      final slab = solid('M14 5h5v14h-5Z');
      for (final cap in ['butt', 'round']) {
        expect(
          await worstJump(tester, (t) => shape(bar(cap), slab, t)),
          lessThan(0.05),
          reason: cap,
        );
      }
    });

    testWidgets('keeps its width until it is gone', (tester) async {
      // An icon without a line has no say in how wide one is.
      final frame = lines('M3 3h18v18H3z');
      final sheet = solid('M2 2h20v20H2Z');
      final thin = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width=".5">'
        '<path d="M2.25 2.25h19.5v19.5H2.25z"/></svg>',
      );
      for (final icon in [frame, thin]) {
        for (final (a, b, t) in [(icon, sheet, 0.4), (sheet, icon, 0.6)]) {
          final painter = shape(a, b, t);
          final ink = await inkOf(tester, painter);
          final middle = ink.at(48, 48);
          expect(middle, closeTo(0.4 / 0.7, 0.01));
          final own = await inkOf(tester, still(icon));
          expect(
            (ink.amount - middle * 80 * 80) / own.amount,
            closeTo(1 - middle, 0.02),
          );
        }
      }
    });
  });

  testWidgets('parts of different strength each fade as one', (tester) async {
    // A frame that holds still, and a sheet that comes up behind it.
    const outline =
        '<path fill="none" stroke="red" stroke-width="2" '
        'stroke-linejoin="round" d="M5 5h14v14H5z"/>';
    final empty = IconGeometry.parse('<svg viewBox="0 0 24 24">$outline</svg>');
    final full = IconGeometry.parse(
      '<svg viewBox="0 0 24 24"><path fill="red" d="M5 5h14v14H5z"/>'
      '$outline</svg>',
    );
    const half = Color(0x80000000);
    for (final (color, chrome) in const [(half, black), (black, half)]) {
      CustomPainter at(double t) => ShapeMorphPainter(
        geometry: ShapeMorphGeometry.build(empty, full, linear),
        spec: linear,
        animation: AlwaysStoppedAnimation<double>(t),
        color: color,
        chromeColor: chrome,
        chromeColorEnd: color,
      );
      final last = await inkOf(tester, at(0.99999));
      final end = await inkOf(tester, at(1));
      expect(last.differenceFrom(end), lessThan(0.01));
      final first = await inkOf(tester, at(0.00001));
      expect(first.darkest, closeTo(chrome.a, 0.01));
    }
  });

  testWidgets('a line widens in step with its shape, not its colour', (
    tester,
  ) async {
    IconGeometry line(String d, double width) => IconGeometry.parse(
      '<svg viewBox="0 0 24 24" fill="none" stroke="red" '
      'stroke-width="$width"><path d="$d"/></svg>',
    );
    final thin = line('M4 12h16', 1), thick = line('M12 4v16', 4);
    const early = ShapeMorphSpec(
      curve: Curves.linear,
      colorCurve: Interval(0, 0.1),
    );
    final ink = await inkOf(tester, shape(thin, thick, 0.2, spec: early));
    final usual = await inkOf(tester, shape(thin, thick, 0.2));
    expect(ink.differenceFrom(usual), lessThan(0.01));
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

    testWidgets('may have what holds still in a colour of its own', (
      tester,
    ) async {
      // Even at either end, where that is not a plain icon in one colour.
      for (final (a, b) in [(on, off), (off, on)]) {
        final g = ShapeMorphGeometry.build(a, b, const ShapeMorphSpec());
        for (final (t, end) in [(0.0, a), (1.0, b)]) {
          final ink = await inkOf(
            tester,
            ShapeMorphPainter(
              geometry: g,
              animation: AlwaysStoppedAnimation<double>(t),
              color: black,
              chromeColor: const Color(0xFFCC0000),
            ),
          );
          final there = await inkOf(tester, still(end));
          expect(ink.differenceFrom(there), lessThan(0.01));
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

    testWidgets('sets off whole, wherever its rings were started', (
      tester,
    ) async {
      // Lucide's eye and its crossed-out form. The pupil starts at three o'clock
      // and keeps a stretch on either side of that.
      final eye = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
        'stroke-linecap="round" stroke-linejoin="round"><path d="M2.062 12.348a1 '
        '1 0 0 1 0-.696 10.75 10.75 0 0 1 19.876 0 1 1 0 0 1 0 .696 10.75 10.75 '
        '0 0 1-19.876 0"/><circle cx="12" cy="12" r="3"/></svg>',
      );
      final off = lines(
        'M10.733 5.076a10.744 10.744 0 0 1 11.205 6.575 1 1 0 0 1 0 .696 10.8 '
        '10.8 0 0 1-1.444 2.49M14.084 14.158a3 3 0 0 1-4.242-4.242M17.479 17.499a'
        '10.75 10.75 0 0 1-15.417-5.151 1 1 0 0 1 0-.696 10.75 10.75 0 0 1 4.446-'
        '5.143M2 2l20 20',
      );
      final g = ShapeMorphGeometry.build(eye, off, const ShapeMorphSpec());
      expect(g.gaps, hasLength(2));
      final first = await inkOf(tester, shape(eye, off, 0.001));
      final last = await inkOf(tester, shape(eye, off, 0.999));
      final from = await inkOf(tester, still(eye));
      final to = await inkOf(tester, still(off));
      expect(first.differenceFrom(from), lessThan(0.02));
      expect(last.differenceFrom(to), lessThan(0.06));
    });

    testWidgets('may keep a line right up to its end', (tester) async {
      // Tabler's trophy. What is left of its rim ends where the rim does, and by
      // the last decimal a hair beyond.
      final cup = lines('M7 4l10 0M17 4v8a5 5 0 0 1 -10 0v-8');
      final left = lines(
        'M8 4h9M17 4v8c0 .31 -.028 .612 -.082 .905m-1.384 2.632a5 5 0 0 1 -8.534 '
        '-3.537v-5',
      );
      final g = ShapeMorphGeometry.build(cup, left, const ShapeMorphSpec());
      expect(g.gaps, hasLength(2));
      for (final (a, b) in [(cup, left), (left, cup)]) {
        for (var i = 0; i <= 20; i++) {
          await inkOf(tester, shape(a, b, i / 20));
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('opens its gaps where they are, however the line is cut', (
      tester,
    ) async {
      // A lid whose curve is all in one piece, and in no way evenly paced.
      final lid = lines('M3 12C3 11 11 -9 21 12');
      final whole = lid.contours.single;
      final a = whole.length * 0.3, b = whole.length * 0.55;
      String cut(double from, double to) {
        // The same curve, written as a hundred short lines.
        final points = [
          for (var i = 0; i <= 100; i++)
            whole.pointAt(from + (to - from) * i / 100),
        ];
        return 'M${points.map((p) => '${p.dx} ${p.dy}').join('L')}';
      }

      final broken = lines(cut(0, a) + cut(b, whole.length));
      final g = ShapeMorphGeometry.build(lid, broken, const ShapeMorphSpec());
      expect(g.gaps.single.parts, hasLength(2));
      final last = await inkOf(tester, shape(lid, broken, 0.9999));
      final done = await inkOf(tester, still(broken));
      expect(last.differenceFrom(done), lessThan(0.01));
      final first = await inkOf(tester, shape(broken, lid, 0.0001));
      expect(first.differenceFrom(done), lessThan(0.01));
    });

    testWidgets('eases what is left over to how the other icon has it', (
      tester,
    ) async {
      // The other set draws the same corner a little further out.
      final on = lines('M4 4h12a4 4 0 0 1 4 4v12');
      final off = lines(
        'M4 4h8M17.87 4.32A4.13 4.13 0 0 1 20.13 8v12M4 20 20 4',
      );
      final g = ShapeMorphGeometry.build(on, off, const ShapeMorphSpec());
      expect(g.gaps.single.parts, hasLength(2));
      for (final (a, b) in [(on, off), (off, on)]) {
        for (final (t, end) in [(0.0001, a), (0.9999, b)]) {
          final near = await inkOf(tester, shape(a, b, t), px: 384);
          final there = await inkOf(tester, still(end), px: 384);
          expect(near.differenceFrom(there), lessThan(0.01));
        }
      }
    });

    test(
      'a dash that happens to lie on an outline is not what is left of it',
      () {
        final frame = lines('M3 3h18v18H3z');
        final chip = lines('M7 7h10v10H7zM12 3h1.5');
        final g = ShapeMorphGeometry.build(frame, chip, const ShapeMorphSpec());
        expect(g.gaps, isEmpty);
        expect(g.pairs.map((p) => p.source), contains(frame.pieces.single));
      },
    );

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
