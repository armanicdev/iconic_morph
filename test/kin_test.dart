import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';

/// What becomes of the parts that two icons have in common, whichever way their files
/// put it.
void main() {
  IconGeometry parse(String attributes, String shapes) =>
      IconGeometry.parse('<svg viewBox="0 0 24 24" $attributes>$shapes</svg>');
  IconGeometry lines(String d, {double width = 2}) => parse(
    'fill="none" stroke="red" stroke-width="$width" stroke-linecap="round" '
        'stroke-linejoin="round"',
    '<path d="$d"/>',
  );
  IconGeometry solid(String d, {String more = ''}) =>
      parse('fill="red" fill-rule="evenodd"', '<path $more d="$d"/>');
  const linear = ShapeMorphSpec(curve: Curves.linear);
  ShapeMorphGeometry plan(
    IconGeometry a,
    IconGeometry b, [
    ShapeMorphSpec spec = linear,
  ]) => ShapeMorphGeometry.build(a, b, spec);
  ShapeMorphPainter shape(IconGeometry a, IconGeometry b, double t) =>
      ShapeMorphPainter(
        geometry: plan(a, b),
        spec: linear,
        animation: AlwaysStoppedAnimation<double>(t),
        color: black,
      );

  /// Holds one of two icons to becoming the other without a thing moving. What both
  /// have stays, and what only one has is as faint in one place as it is [there].
  Future<void> expectInPlace(
    WidgetTester tester,
    IconGeometry one,
    IconGeometry other,
    (int, int) there, {
    List<double> at = const [0.4, 0.5, 0.6],
  }) async {
    for (final (a, b, isBack) in [(one, other, false), (other, one, true)]) {
      final first = await inkOf(tester, still(a));
      final last = await inkOf(tester, still(b));
      for (final u in at) {
        final t = isBack ? 1 - u : u;
        final ink = await inkOf(tester, shape(a, b, t));
        final faint = ink.at(there.$1, there.$2);
        expect(faint, inExclusiveRange(0.1, 0.9));
        for (var y = 2; y < 96; y += 4) {
          for (var x = 2; x < 96; x += 4) {
            final p = first.at(x, y), q = last.at(x, y);
            final due = p == q ? p : faint;
            expect(ink.at(x, y), closeTo(due, 0.02), reason: '$x $y $t');
          }
        }
      }
    }
  }

  const ring = 'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18z';

  group('an outline becomes the same path, filled', () {
    final outline = lines('${ring}M8 12h8');
    final filled = solid('${ring}M8 11h8a1 1 0 0 1 0 2h-8a1 1 0 0 1 0-2z');

    testWidgets('and stays where it is, all of it at once', (tester) async {
      for (final (a, b, t) in [
        (outline, filled, 0.35),
        (filled, outline, 0.65),
      ]) {
        final g = plan(a, b);
        expect((g.exits.length, g.enters.length), (0, 0));
        final ink = await inkOf(tester, shape(a, b, t), px: 240);
        for (final (x, y) in const [(3, 12), (21, 12), (12, 3), (12, 21)]) {
          expect(ink.at(10 * x, 10 * y), 1);
        }
        // It thins away rather than fade. What it still covers is as dark as ever, and
        // where it no longer is there is nothing.
        expect(ink.at(120, 24), 1);
        expect(ink.at(120, 21), 0);
        // And its mark turns from ink into none on the spot.
        expect(ink.at(120, 120), closeTo(0.65, 0.01));
      }
    });

    testWidgets('fading as one with it', (tester) async {
      IconGeometry faint(IconGeometry icon, String shapes) =>
          parse('opacity=".5"', shapes);
      final a = faint(
        outline,
        '<path fill="none" stroke="red" stroke-width="2" d="$ring"/>',
      );
      final b = faint(
        filled,
        '<path fill="red" fill-rule="evenodd" d="${ring}M8 11h8v2h-8z"/>',
      );
      for (final t in const [0.1, 0.35, 0.6]) {
        final ink = await inkOf(tester, shape(a, b, t));
        expect(ink.darkest, closeTo(0.5, 0.01), reason: '$t');
      }
    });
  });

  testWidgets('a ring stays as it fills in with several solids', (
    tester,
  ) async {
    // A ball with two seams, and the three fields between them.
    final ball = lines(
      '${ring}M6 5.3a9 9 0 0 1 0 13.4M18 5.3a9 9 0 0 0 0 13.4',
    );
    final fields = solid(
      'M6 4A10 10 0 0 1 18 4A10 10 0 0 0 18 20A10 10 0 0 1 6 20A10 10 0 0 0 6 4z'
      'M4.5 5.39A8 8 0 0 1 4.5 18.61A10 10 0 0 1 4.5 5.39z'
      'M19.5 5.39A8 8 0 0 0 19.5 18.61A10 10 0 0 0 19.5 5.39z',
    );
    for (final (a, b) in [(ball, fields), (fields, ball)]) {
      final g = plan(a, b);
      expect((g.exits.length, g.enters.length), (0, 0));
    }
    final ink = await inkOf(tester, shape(ball, fields, 0.3));
    for (final (x, y) in const [(3, 12), (21, 12), (12, 3), (12, 21)]) {
      expect(ink.at(4 * x, 4 * y), greaterThan(0.99), reason: '$x, $y');
    }
  });

  testWidgets('a mark is gone before another comes in its place', (
    tester,
  ) async {
    final plus = lines('${ring}M12 8v8M8 12h8', width: 1.5);
    final check = solid(
      'M12 2.25a9.75 9.75 0 1 0 0 19.5a9.75 9.75 0 1 0 0-19.5z'
      'M16.6 9.4l-5.6 7.4-3.6-3.6 1.4-1.4 2 2 4.2-5.6z',
    );
    for (final (a, b) in [(plus, check), (check, plus)]) {
      final g = plan(a, b);
      // The two bars of the plus, and nothing but those.
      expect(g.exits.length + g.enters.length, 2);
      expect(g.pairs, hasLength(1));
    }
    final ink = await inkOf(tester, shape(plus, check, 0.45), px: 240);
    expect(ink.at(130, 132), lessThan(0.05), reason: 'in the tick');
    expect(ink.at(120, 90), closeTo(ink.at(60, 120), 0.02), reason: 'the plus');
  });

  test('of three waves and one, the speaker is the speaker', () {
    const wave = 'M15 8a5 5 0 0 1 0 8l1 1a6.5 6.5 0 0 0 0-10z';
    final loud = solid(
      'M2 9h4l6-5v16l-6-5h-4z$wave'
      'M17 6a8 8 0 0 1 0 12l1 1a9.5 9.5 0 0 0 0-14z'
      'M19 4a11 11 0 0 1 0 16l1 1a12.5 12.5 0 0 0 0-18z',
    );
    final quiet = solid(
      'M5 9h4l6-5v16l-6-5h-4zM18 8a5 5 0 0 1 0 8l1 1a6.5 6.5 0 0 0 0-10z',
    );
    final there = plan(loud, quiet), back = plan(quiet, loud);
    expect(there.exits, hasLength(2));
    expect(back.enters, hasLength(2));
    expect(there.exits, isNot(contains(loud.pieces.first)));
    expect(back.enters, isNot(contains(loud.pieces.first)));
  });

  test('a dash that lies on a ring is not the ring', () {
    // A lens, and the lens moved into a corner of what it is to look at, with dashes
    // for a frame that happen to lie on where it was.
    final lens = solid(
      'M10 2a8 8 0 1 0 0 16a8 8 0 1 0 0-16zM10 4a6 6 0 1 1 0 12a6 6 0 1 1 0-12z',
    );
    final area = solid(
      'M15 9a6 6 0 1 0 0 12a6 6 0 1 0 0-12zM15 11a4 4 0 1 1 0 8a4 4 0 1 1 0-8z'
      'M2 8.5h2v3h-2zM8.5 2h3v2h-3z',
    );
    for (final (a, b) in [(lens, area), (area, lens)]) {
      final g = plan(a, b);
      expect(g.pairs, hasLength(1));
      expect(g.exits.length + g.enters.length, 2);
    }
  });

  group('a knob slides to where it goes', () {
    String track(num x, num r) =>
        'M7 6h10a6 6 0 0 1 0 12h-10a6 6 0 0 1 0-12z'
        'M$x ${12 - r}a$r $r 0 1 0 0 ${2 * r}a$r $r 0 1 0 0-${2 * r}z';

    testWidgets('however large it is', (tester) async {
      // One that leaves hardly any room to its track.
      String tight(num x) =>
          'M7 7h10a5 5 0 0 1 0 10h-10a5 5 0 0 1 0-10z'
          'M$x 7.5a4.5 4.5 0 1 0 0 9a4.5 4.5 0 1 0 0-9z';
      for (final (a, b) in [
        (track(7, 5), track(17, 5)),
        (tight(7), tight(17)),
      ]) {
        final ink = await inkOf(tester, shape(solid(a), solid(b), 0.5));
        expect(ink.at(48, 48), 0);
        expect(ink.at(5 * 4, 48), 1);
        expect(ink.at(19 * 4, 48), 1);
      }
    });

    testWidgets('and if its track has an outline as well', (tester) async {
      const more = 'stroke="red" stroke-width="2"';
      final ink = await inkOf(
        tester,
        shape(
          solid(track(8, 4), more: more),
          solid(track(16, 4), more: more),
          0.5,
        ),
      );
      expect(ink.at(48, 48), 0);
      expect(ink.at(5 * 4, 48), 1);
      expect(ink.at(19 * 4, 48), 1);
    });
  });

  group('an icon with a frame around it', () {
    const frame =
        'M6 3h12a3 3 0 0 1 3 3v12a3 3 0 0 1-3 3h-12a3 3 0 0 1-3-3v-12a3 3 0 0 1 3-3z';
    // A padlock, and the letter R put together from four strokes.
    const lock =
        'M6 10h12a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2h-12a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2z'
        'M8 10v-3a4 4 0 0 1 8 0v3';
    const lockSmall =
        'M9 11h6a1 1 0 0 1 1 1v3a1 1 0 0 1-1 1h-6a1 1 0 0 1-1-1v-3a1 1 0 0 1 1-1z'
        'M10 11v-1.5a2 2 0 0 1 4 0v1.5';
    const letter = 'M9 12v-5h4a2.5 2.5 0 0 1 0 5h-2M9 12v5M9 12h2M11 12l3.5 5';
    const letterSmall =
        'M9.6 12v-4h3.2a2 2 0 0 1 0 4h-1.6M9.6 12v4M9.6 12h1.6M11.2 12l2.8 4';

    testWidgets('is the same, only smaller', (tester) async {
      for (final (whole, small, n) in [
        (lock, lockSmall, 2),
        (letter, letterSmall, 4),
      ]) {
        final icon = lines(whole), framed = lines('$frame$small');
        for (final (a, b) in [(icon, framed), (framed, icon)]) {
          final g = plan(a, b);
          expect(g.pairs, hasLength(n));
          expect(g.gaps, isEmpty);
          final others = [...g.exits, ...g.enters];
          expect(others, [framed.pieces.first], reason: 'the frame');
        }
        // All of it goes the same way at the same time.
        final half = plan(icon, framed);
        final scale =
            half.pairs.first.target.length / half.pairs.first.source.length;
        for (final pair in half.pairs) {
          expect(pair.target.length / pair.source.length, closeTo(scale, 0.12));
        }
      }
    });

    test('has dots where there was no room for rings', () {
      final percent = lines(
        'M19 5L5 19M6.5 4a2.5 2.5 0 1 0 0 5a2.5 2.5 0 1 0 0-5z'
        'M17.5 15a2.5 2.5 0 1 0 0 5a2.5 2.5 0 1 0 0-5z',
      );
      final framed = lines('${frame}M9.5 9.5h.01M14.5 9.5l-5 5M14.5 14.5h.01');
      expect(plan(percent, framed).enters, [framed.pieces.first]);
      expect(plan(framed, percent).exits, [framed.pieces.first]);
    });

    test('is not looked for where there is more than one of it', () {
      String squares(int n, double size) =>
          [
            for (var i = 0; i < n * n; i++)
              'M${3 + i % n * (18 - size) / (n - 1)} ${3 + i ~/ n * (18 - size) / (n - 1)}'
                  'h${size}v${size}h-${size}z',
          ].join();
      final four = solid(squares(2, 8)), nine = solid(squares(3, 5));
      final g = plan(four, nine);
      expect(g.pairs, hasLength(4));
      for (final pair in g.pairs) {
        // To the corners, not to four next to each other.
        final to = pair.target.centroid - const Offset(12, 12);
        expect(to.dx.abs(), greaterThan(5));
        expect(to.dy.abs(), greaterThan(5));
        expect(
          (pair.source.centroid - pair.target.centroid).distance,
          lessThan(3),
        );
      }
    });

    test('may be anywhere, and any part of what is there', () {
      // A minus and a plus, and between them a stroke.
      final plus = lines('M12 5v14M5 12h14');
      final both = lines('M7 3v8M3 7h8M19 5L5 19M13 18h8');
      final g = plan(plus, both);
      expect(g.enters, both.pieces.sublist(2));
    });
  });

  group('what has only moved a little', () {
    // A padlock that makes room for its shackle as that opens.
    final locked = solid(
      'M5 10h2v-3a5 5 0 0 1 10 0v3h2v11h-14zM9 10v-3a3 3 0 0 1 6 0v3z'
      'M7 12h10v7h-10z',
    );
    final open = solid(
      'M2 10h10v-3a5 5 0 0 1 10 0v3h-2v-3a3 3 0 0 0-6 0v3h2v11h-14z'
      'M4 12h10v7h-10z',
    );

    testWidgets('slides over, and only the rest of it fades', (tester) async {
      for (final t in const [0.3, 0.5, 0.8]) {
        final ink = await inkOf(tester, shape(locked, open, t), px: 240);
        double at(double x, double y) =>
            ink.at((10 * x).round(), (10 * y).round());
        // The body is all there, and nothing is in it.
        final left = 5 - 3 * t;
        expect(at(left + 1, 15), closeTo(1, 0.01), reason: 'left at $t');
        expect(at(left + 13, 15), closeTo(1, 0.01), reason: 'right at $t');
        expect(at(left + 7, 20), closeTo(1, 0.01), reason: 'below at $t');
        expect(at(left + 7, 15), 0, reason: 'inside at $t');
        // One of the legs is there before, and another one after.
        expect(at(left + 3, 8), closeTo(1 - t, 0.01), reason: 'shut at $t');
        expect(at(left + 19, 8), closeTo(t, 0.01), reason: 'open at $t');
        final back = await inkOf(tester, shape(open, locked, 1 - t), px: 240);
        expect(back.differenceFrom(ink), lessThan(0.01));
      }
    });

    testWidgets('is itself again at either end', (tester) async {
      for (final (a, b) in [(locked, open), (open, locked)]) {
        for (final (t, icon) in [(0.0, a), (1.0, b)]) {
          final ink = await inkOf(tester, shape(a, b, t), px: 240);
          final whole = await inkOf(tester, still(icon), px: 240);
          expect(ink.differenceFrom(whole), 0);
        }
      }
    });

    testWidgets('takes its outline with it', (tester) async {
      // A block is split in two, and both are a little to the right of it. The line
      // is another one, and stays where it is.
      IconGeometry outlined(String d) => parse(
        'fill="red" stroke="red" stroke-width="2"',
        '<path fill="none" stroke-width="1" d="M2 22h20"/><path d="$d"/>',
      );
      final whole = outlined('M2 4h14v14h-14z');
      final split = outlined('M6 4h4v14h-4zM16 4h4v14h-4z');
      for (final (a, b) in [(whole, split), (split, whole)]) {
        expect(await worstJump(tester, (t) => shape(a, b, t)), lessThan(0.03));
        final ink = await inkOf(tester, shape(a, b, 0.5));
        expect(ink.at(12, 88), 1);
        // Half way, its edges are half way over.
        expect(ink.at(10, 44), 0);
        expect(ink.at(14, 44), closeTo(1, 0.02));
      }
    });

    test('bends if it can', () {
      const head = 'a4 4 0 1 0 0 8a4 4 0 1 0 0-8z';
      const chest = 'a7 7 0 0 1 14 0z';
      // Before anything else there is a mark, which has nothing to do with it.
      final one = solid('M2 2h2v2h-2zM12 3${head}M5 21$chest');
      final two = solid(
        'M9 3${head}M2 21${chest}M14 3a4 4 0 0 1 0 8a6 6 0 0 0 0-8z'
        'M17 14.5a7 7 0 0 1 5 6.5h-3a9 9 0 0 0-2-6.5z',
      );
      for (final (a, b, by) in [(one, two, -3), (two, one, 3)]) {
        final g = plan(a, b);
        for (final i in const [1, 2]) {
          final from = a.pieces[a == one ? i : i - 1];
          final pair = g.pairs.singleWhere((pair) => pair.source == from);
          final way = pair.target.centroid - pair.source.centroid;
          expect(way.dx, closeTo(by, 0.01));
          expect(way.dy, closeTo(0, 0.01));
        }
      }
    });
  });

  group('a chevron in a set of solids', () {
    final down = solid(
      'M5 9a1 1 0 0 1 1.4-1.4l5.6 5.6l5.6-5.6a1 1 0 0 1 1.4 1.4l-6.3 6.3'
      'a1 1 0 0 1-1.4 0z',
    );

    testWidgets('turns over by way of a line', (tester) async {
      final up = solid(
        'M5 15a1 1 0 0 0 1.4 1.4l5.6-5.6l5.6 5.6a1 1 0 0 0 1.4-1.4l-6.3-6.3'
        'a1 1 0 0 0-1.4 0z',
      );
      final whole = await inkOf(tester, still(down));
      for (final (a, b) in [(down, up), (up, down)]) {
        final ink = await inkOf(tester, shape(a, b, 0.5));
        expect(ink.bounds.height, lessThan(whole.bounds.height / 2));
        expect(ink.amount / whole.amount, inInclusiveRange(0.8, 1.2));
      }
    });
  });

  test('a line that is smaller all along has lost nothing', () {
    // A page, and two of them. Only the second is where the first was, or nearly.
    final page = lines('M4 3h16v18h-16zM8 8h8M8 12h8');
    final inner = lines('M5 4h14v16h-14zM8.6 8.4h6.8M8.6 12h6.8M2 6v12');
    final g = plan(page, inner);
    expect(g.gaps, isEmpty);
    expect(g.pairs, hasLength(3));
    // And two dashes within a unit of a frame are not what is left of it.
    final dashes = plan(lines('M3 3h18v18h-18z'), lines('M4 8v8M20 8v8'));
    expect(dashes.gaps, isEmpty);
  });

  group('what is left of a line', () {
    final bar = lines('M4 12h16');

    test('may be all that can be told of it', () {
      // At the other end there hangs a box, one side of which lies on it.
      final cut = lines('M4 12h2.2M13.5 12h6v2h-6z');
      for (final (a, b) in [(bar, cut), (cut, bar)]) {
        final g = plan(a, b);
        expect(g.gaps.single.parts, [cut.pieces.first]);
        expect([...g.exits, ...g.enters], [cut.pieces.last]);
      }
    });

    testWidgets('stays, though it goes on as something else', (tester) async {
      final cut = lines('M4 12h4M16 12h4v4');
      for (final (a, b) in [(bar, cut), (cut, bar)]) {
        for (final t in const [0.2, 0.5, 0.8]) {
          final ink = await inkOf(tester, shape(a, b, t));
          expect(ink.at(24, 48), greaterThan(0.99), reason: 'left at $t');
          expect(ink.at(74, 48), greaterThan(0.99), reason: 'right at $t');
        }
      }
    });

    test('is that, whatever dot has come to lie on it', () {
      final whole = lines(ring);
      final cut = lines(
        'M12 3a9 9 0 0 1 9 9M12 21a9 9 0 0 1-9-9M5.636 5.636l1 1M18.4 18.4h.01',
      );
      final g = plan(whole, cut);
      expect(g.gaps.single.parts, cut.pieces.sublist(0, 2));
      expect(g.enters, cut.pieces.sublist(2));
    });

    test('is not a line that is only shorter', () {
      final smaller = lines('M5 11h14');
      for (final (a, b) in [(bar, smaller), (smaller, bar)]) {
        final g = plan(a, b);
        expect((g.gaps.length, g.pairs.length), (0, 1));
      }
    });

    test('is never far from it, whatever passes for the same', () {
      final off = lines('M4 15h5M15 15h5');
      for (final tolerance in const [0.25, 1.0, 1.4]) {
        final g = plan(bar, off, ShapeMorphSpec(stillTolerance: tolerance));
        expect(g.gaps, isEmpty, reason: '$tolerance');
      }
    });
  });

  test('what is just the same stays, and not what is nearly so', () {
    final one = lines('M4 12h16');
    final two = lines('M4 12.2h16M4 12h16M4 11.9h16');
    final g = plan(one, two);
    expect(g.still, [two.pieces[1]]);
    expect(plan(two, one).still, [one.pieces.single]);
    expect(plan(two, one).exits, [two.pieces[0], two.pieces[2]]);
  });

  test('a menu folds into a cross, however much passes for the same', () {
    final menu = lines('M4 6h16M4 12h16M4 18h16'),
        cross = lines('M6 6l12 12M18 6l-12 12');
    for (final tolerance in const [0.0, 0.25, 1.0, 2.0]) {
      final g = plan(menu, cross, ShapeMorphSpec(stillTolerance: tolerance));
      expect(g.exits, [menu.pieces[1]], reason: '$tolerance');
      expect((g.gaps.length, g.pairs.length), (0, 2), reason: '$tolerance');
    }
  });

  testWidgets('what is new inside a shape comes up where it is', (
    tester,
  ) async {
    // A sheet of paper, and the same with a zip that hangs together with its edge.
    const wall = 'M4 2h16v20h-16z';
    final sheet = solid('${wall}M6 4v16h12v-16z');
    final zipped = solid(
      '${wall}M6 4v16h4v-2h-1v-2h2v-1h-2v-2h2v-1h-2v-2h2v-1h2v1h2v2h-2v1h2v2h-2v1h2v2'
      'h-1v2h4v-16z',
    );
    // The zip is as faint in one place as in another, and nothing else changes.
    await expectInPlace(tester, sheet, zipped, (48, 60));
  });

  testWidgets('what is cut out of a shape is gone from where it was', (
    tester,
  ) async {
    final block = solid('M3 4h18v16h-18z');
    final slotted = solid('M3 4h8v12h2v-12h8v16h-18z');
    await expectInPlace(tester, block, slotted, (48, 30));
  });

  testWidgets('a shelf in a frame comes up where it is', (tester) async {
    const frame = 'M3 3h18v18h-18z';
    await expectInPlace(
      tester,
      solid('${frame}M5 5h14v14h-14z'),
      solid('${frame}M5 5h14v9h-14zM5 16h14v3h-14z'),
      (48, 60),
    );
  });

  testWidgets('what is open at a corner fills in where it is', (tester) async {
    // To make room for a badge, say. As a solid that has no more of a hole than what
    // it turns into.
    final open = solid('M3 3h18v11h-2v-9h-14v14h9v2h-11z');
    final filled = solid('M3 3h18v11h-7v7h-11z');
    await expectInPlace(tester, open, filled, (40, 40), at: const [0.3, 0.4]);
  });

  testWidgets('a tile comes up behind the sign that is cut out of it', (
    tester,
  ) async {
    const tile = 'M2 2h20v20h-20z';
    // Neither the bars nor the lines are where they are cut out.
    final cut = solid('${tile}M6 7h12v2h-12zM6 11h12v2h-12zM6 15h12v2h-12z');
    for (final bars in [
      solid('M3 5h18v2h-18zM3 11h18v2h-18zM3 17h18v2h-18z'),
      lines('M4 6h16M4 12h16M4 18h16'),
    ]) {
      for (final (a, b) in [(bars, cut), (cut, bars)]) {
        final g = plan(a, b);
        expect((g.exits.length, g.enters.length), (0, 0));
        for (final u in const [0.2, 0.4]) {
          final ink = await inkOf(tester, shape(a, b, a == bars ? u : 1 - u));
          final faint = ink.at(12, 14);
          expect(faint, inExclusiveRange(0.1, 0.9));
          expect(ink.at(84, 84), closeTo(faint, 0.01));
          expect(ink.at(18, 48), closeTo(1, 0.01), reason: 'a bar on the tile');
          expect(ink.at(48, 48), closeTo(1 - faint, 0.01), reason: 'cut out');
        }
      }
    }
    // A sign that is there again only gets smaller, even if a tile has room for it.
    final arrow = solid('M2 10.5h12v-6.5l8 8l-8 8v-6.5h-12z');
    final framed = solid(
      '${tile}M8.5 8.5h7v7h-7zM8.7 11.5h4v-2.17l2.67 2.67l-2.67 2.67v-2.17h-4z',
    );
    expect(plan(arrow, framed).pairs.single.target, framed.pieces.last);
    expect(plan(framed, arrow).pairs.single.source, framed.pieces.last);
  });

  testWidgets('what is there in part and in pieces stays', (tester) async {
    // A bar that grows two feet, and comes apart between them.
    final bar = solid('M3 11h18v2h-18z');
    final feet = solid('M3 11h5v8h-5zM9 11h6v2h-6zM16 11h5v8h-5z');
    for (final (a, b) in [(bar, feet), (feet, bar)]) {
      final ink = await inkOf(tester, shape(a, b, 0.5));
      for (final x in const [14, 22, 30, 40, 48, 56, 66, 74, 82]) {
        expect(ink.at(x, 48), greaterThan(0.99), reason: '$x');
      }
    }
    // And a block becomes what is left of it, not what has come up beside it.
    final block = solid('M8 4h4v10h-4z');
    final left = solid('M4 8h4v12h-4zM10 4h2v4h-2z');
    expect(plan(block, left).pairs.single.target, left.pieces.last);
    expect(plan(left, block).pairs.single.source, left.pieces.last);
  });

  testWidgets('a slit is not a knob', (tester) async {
    // An envelope with a corner missing, and with its flap as a slit in it.
    final open = solid('M2 3h20v10h-2v-6h-16v12h9v2h-11zM4 4h16v2h-16z');
    final filled = solid('M2 3h20v10h-9v8h-11zM6 7h12v.8h-12z');
    for (final t in const [0.3, 0.5]) {
      final ink = await inkOf(tester, shape(open, filled, t));
      for (final (x, y) in const [(12, 60), (32, 80), (84, 36), (48, 14)]) {
        expect(ink.at(x, y), greaterThan(0.99), reason: '$x, $y');
      }
    }
  });

  testWidgets('a divider slides to the other side', (tester) async {
    IconGeometry window(int x) => solid(
      'M2 3h20v18h-20zM3 4h${x - 3}v16h-${x - 3}z'
      'M${x + 1} 4h${20 - x}v16h-${20 - x}z',
    );
    final ink = await inkOf(tester, shape(window(15), window(8), 0.5), px: 240);
    for (var x = 40; x < 205; x += 10) {
      expect(ink.at(x, 120), x == 120 ? 1 : 0, reason: '$x');
    }
  });

  testWidgets('a line that waits is not caught up in what dissolves', (
    tester,
  ) async {
    // Whether it is filled or not, the nose in this face has an outline.
    IconGeometry face(String nose) => parse(
      'fill="none" stroke="red" stroke-width="2"',
      '<path d="$ring"/><path fill="$nose" d="M9 14l3-5 3 5z"/>',
    );
    final open = face('none'), full = face('red');
    for (final (a, b) in [(open, full), (full, open)]) {
      for (final t in const [0.1, 0.5, 0.9]) {
        final ink = await inkOf(tester, shape(a, b, t));
        for (final (x, y) in const [(3, 12), (21, 12), (12, 3), (12, 21)]) {
          expect(ink.at(4 * x, 4 * y), greaterThan(0.99), reason: '$x $y');
        }
      }
    }
  });

  testWidgets('two tones stay two tones', (tester) async {
    // Either comes apart where it is, or grows together again.
    IconGeometry tones(String light, String dark) =>
        parse('fill="red"', '<path opacity=".2" d="$light"/><path d="$dark"/>');
    final whole = tones('M2 2h8v20h-8z', 'M14 2h8v20h-8z');
    final parts = tones(
      'M2 2h8v8h-8zM2 14h8v8h-8z',
      'M14 2h8v8h-8zM14 14h8v8h-8z',
    );
    for (final t in const [0.001, 0.5, 0.999]) {
      for (final (a, b) in [(whole, parts), (parts, whole)]) {
        final ink = await inkOf(tester, shape(a, b, t));
        expect(ink.at(24, 24), closeTo(0.2, 0.01));
        expect(ink.at(72, 24), 1);
      }
    }
  });

  testWidgets('what lies over something else does not show through it', (
    tester,
  ) async {
    // The solid form of an outline, put together from two that overlap.
    final outline = lines('M3 3h18v18h-18z');
    final filled = parse(
      'fill="red"',
      '<path d="M2 2h20v14h-20z"/><path d="M2 10h20v12h-20z"/>',
    );
    for (final t in const [0.1, 0.3, 0.5]) {
      for (final (a, b, u) in [
        (outline, filled, t),
        (filled, outline, 1 - t),
      ]) {
        final ink = await inkOf(tester, shape(a, b, u));
        final once = ink.at(48, 24);
        expect(once, inExclusiveRange(0.05, 0.95));
        expect(ink.at(48, 52), closeTo(once, 0.01), reason: '$t');
      }
    }
  });

  testWidgets('it is the same way back as there', (tester) async {
    // Two padlocks for which it would take a mess to get from the one to the other, and
    // only half of one to get back.
    final locked = solid(
      'M18 10.5a3 3 0 0 1 3 3v6a3 3 0 0 1-3 3h-12a3 3 0 0 1-3-3v-6a3 3 0 0 1 3-3v-3'
      'a6 6 0 0 1 12 0zM12 3.5a4 4 0 0 1 4 4v3h-8v-3a4 4 0 0 1 4-4z'
      'M18 12.5h-12a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-6a1 1 0 0 0-1-1z',
    );
    final open = solid(
      'M19 7h-2a4 4 0 0 0-8 0v3h9a3 3 0 0 1 3 3v6a3 3 0 0 1-3 3h-12a3 3 0 0 1-3-3v-6'
      'a3 3 0 0 1 3-3h1v-3a6 6 0 0 1 12 0z'
      'M18 12h-12a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-6a1 1 0 0 0-1-1z',
    );
    // And a block with a slot near its end, and one without.
    final slotted = solid('M4 4h2v13h1v-13h13v18h-16z');
    final block = solid('M4 4h15v18h-15z');
    for (final (a, b) in [(locked, open), (slotted, block)]) {
      for (final t in const [0.25, 0.5, 0.75]) {
        final there = await inkOf(tester, shape(a, b, t));
        final back = await inkOf(tester, shape(b, a, 1 - t));
        expect(back.differenceFrom(there), lessThan(0.02), reason: '$t');
      }
    }
  });

  testWidgets('what is drawn as one shows no joints', (tester) async {
    // A bold ring in four strips, which meet across the pixels.
    final strips = solid(
      'M18.364 5.636a9 9 0 0 1 0 12.728l-1.414-1.414a7 7 0 0 0 0-9.9z'
      'M18.364 18.364a9 9 0 0 1-12.728 0l1.414-1.414a7 7 0 0 0 9.9 0z'
      'M5.636 18.364a9 9 0 0 1 0-12.728l1.414 1.414a7 7 0 0 0 0 9.9z'
      'M5.636 5.636a9 9 0 0 1 12.728 0l-1.414 1.414a7 7 0 0 0-9.9 0z',
    );
    expect(strips.pieces.length, greaterThan(1));
    final thin = lines('M12 4a8 8 0 1 0 0 16a8 8 0 1 0 0-16z', width: 1.5);
    for (final (a, b, t) in [(thin, strips, 0.9), (strips, thin, 0.1)]) {
      final ink = await inkOf(tester, shape(a, b, t));
      for (final (x, y) in const [(70, 70), (25, 70), (25, 25), (70, 25)]) {
        expect(ink.at(x, y), greaterThan(0.99), reason: 'at $x, $y');
      }
    }
    // Two lines across each other, and the panes of the window they make.
    final bars = lines('M4 4h16v16h-16zM12 4v16M4 12h16');
    final panes = solid('M3 3h8v8h-8zM13 3h8v8h-8zM3 13h8v8h-8zM13 13h8v8h-8z');
    for (final (a, b, t) in [
      for (final t in const [0.1, 0.2, 0.3]) ...[
        (bars, panes, t),
        (panes, bars, 1 - t),
      ],
    ]) {
      final ink = await inkOf(tester, shape(a, b, t));
      expect(ink.at(48, 48), inExclusiveRange(0.2, 0.95));
      expect(ink.at(48, 48), closeTo(ink.at(48, 32), 0.01));
    }
  });

  testWidgets('a shape and its outline fade as one', (tester) async {
    const ink = 'fill="red" stroke="red" stroke-width="3" opacity=".5"';
    final disc = parse(
      '',
      '<path $ink d="M12 5a7 7 0 1 0 0 14a7 7 0 1 0 0-14z"/>',
    );
    final box = parse('', '<path $ink d="M4 8h16v8h-16z"/>');
    final line = parse(
      '',
      '<path fill="none" stroke="red" opacity=".5" d="M4 8h16v8h-16z"/>',
    );
    for (final (a, b) in [(disc, box), (disc, line), (line, disc)]) {
      final first = await inkOf(tester, shape(a, b, 0));
      expect(
        (await inkOf(tester, shape(a, b, 1e-4))).differenceFrom(first),
        lessThan(0.01),
      );
      final last = await inkOf(tester, shape(a, b, 1));
      expect(
        (await inkOf(tester, shape(a, b, 1 - 1e-4))).differenceFrom(last),
        lessThan(0.01),
      );
      for (final t in const [0.2, 0.5, 0.8]) {
        expect(
          (await inkOf(tester, shape(a, b, t))).darkest,
          lessThan(0.51),
          reason: '$t',
        );
      }
    }
  });

  testWidgets('solids with an outline keep what they share', (tester) async {
    // Half of each is not all of it, unless the two are added up.
    IconGeometry inked(String d) =>
        solid(d, more: 'stroke="red" stroke-width="1"');
    final sheet = inked('M4 4h16v16h-16z');
    final cut = inked('M4 4h5v16h-5zM15 4h5v16h-5z');
    for (final t in const [0.25, 0.5, 0.75]) {
      final ink = await inkOf(tester, shape(sheet, cut, t));
      expect(ink.at(4 * 6, 48), greaterThan(0.99), reason: '$t');
      expect(ink.at(4 * 17, 48), greaterThan(0.99), reason: '$t');
    }
  });

  testWidgets('sharp corners that open do not snap', (tester) async {
    IconGeometry sharp(String d, String join) => parse(
      'fill="none" stroke="red" stroke-linejoin="$join"',
      '<path d="$d"/>',
    );
    final play = sharp('M6 4l12 8l-12 8z', 'round');
    final pause = sharp('M8 4v16M16 4v16', 'miter');
    for (final (a, b) in [(play, pause), (pause, play)]) {
      expect(await worstJump(tester, (t) => shape(a, b, t)), lessThan(0.05));
    }
  });

  test('in a crowd, what is the same still stays', () {
    String dots(int moved) =>
        [
          for (var i = 0; i < 300; i++)
            'M${2 + i % 20 + (i == moved ? 0.5 : 0)} ${2 + i ~/ 20}h.01',
        ].join();
    final g = plan(lines(dots(7), width: 0.5), lines(dots(200), width: 0.5));
    expect(g.still, hasLength(298));
    expect(g.pairs, hasLength(2));
    // And where nothing is, it does not take for ever to say so.
    final clock = Stopwatch()..start();
    String rings(double size) =>
        [
          for (var i = 0; i < 400; i++)
            'M${2 + i % 20} ${2 + i ~/ 20}a$size $size 0 1 0 0 ${2 * size}a$size $size 0 1 0 0-${2 * size}z',
        ].join();
    expect(plan(solid(rings(0.2)), solid(rings(0.6))).pairs, isNotEmpty);
    expect(clock.elapsedMilliseconds, lessThan(1000));
  });
}
