import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';

IconGeometry lines(String d) => IconGeometry.parse(
  '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
  'stroke-linecap="round" stroke-linejoin="round"><path d="$d"/></svg>',
);

void main() {
  final icons = <String, IconGeometry>{
    for (final e in Icons.all.entries) e.key: IconGeometry.parse(e.value),
  };

  CustomPainter worm(
    IconGeometry from,
    IconGeometry to,
    double t, {
    IconMorphPlan plan = const IconMorphPlan(),
    bool reverse = false,
    double? strokeWidth,
  }) => IconicMorphPainter(
    geom: MorphGeometry.build(from, to, plan),
    plan: plan,
    color: black,
    progress: AlwaysStoppedAnimation<double>(t),
    reverse: reverse,
    strokeWidth: strokeWidth,
  );

  group('IconicMorph', () {
    testWidgets('begins as one icon and ends as the other, to the pixel', (
      tester,
    ) async {
      for (final a in icons.entries) {
        for (final b in icons.entries) {
          final start = await inkOf(tester, worm(a.value, b.value, 0));
          final end = await inkOf(tester, worm(a.value, b.value, 1));
          final from = await inkOf(tester, still(a.value));
          final to = await inkOf(tester, still(b.value));
          final name = '${a.key} to ${b.key}';
          expect(start.differenceFrom(from), lessThan(0.002), reason: name);
          expect(end.differenceFrom(to), lessThan(0.002), reason: name);
        }
      }
    });

    testWidgets('never leaves the icon\'s box, whatever the pair', (
      tester,
    ) async {
      for (final a in icons.values) {
        for (final b in icons.values) {
          final g = MorphGeometry.build(a, b, const IconMorphPlan());
          for (var i = 0; i <= 60; i++) {
            final p = g.pointAt(g.lTot * i / 60);
            expect(p.dx, inInclusiveRange(-0.5, 24.5));
            expect(p.dy, inInclusiveRange(-0.5, 24.5));
          }
        }
      }
    });

    testWidgets('a solid with an outline of its own drains and floods too', (
      tester,
    ) async {
      // How a Lucide icon is filled in: the same path, with a fill as well.
      final filled = IconGeometry.parse(
        Icons.heart.replaceFirst('fill="none"', 'fill="currentColor"'),
      );
      final whole = (await inkOf(tester, still(filled))).amount;
      final menu = icons['menu']!;
      for (final (from, to) in [(filled, menu), (menu, filled)]) {
        var before = await inkOf(tester, worm(from, to, 0));
        for (var i = 1; i <= 40; i++) {
          final now = await inkOf(tester, worm(from, to, i / 40));
          expect(
            (now.amount - before.amount).abs() / whole,
            lessThan(0.2),
            reason: 'in frame $i of 40',
          );
          before = now;
        }
      }
    });

    testWidgets('what arrives at the very end is not there before', (
      tester,
    ) async {
      const plan = IconMorphPlan(flipStart: 1);
      final menu = icons['menu']!, close = icons['close']!;
      final start = await inkOf(tester, worm(menu, close, 0.001, plan: plan));
      final whole = await inkOf(tester, still(menu));
      expect(start.differenceFrom(whole), lessThan(0.05));
    });

    testWidgets('no part jumps as its turn to leave comes', (tester) async {
      // The rays of a sun go one after another, each too short to fade for as
      // long as the plan would like.
      final sun = lines(
        'M8 12a4 4 0 1 0 8 0a4 4 0 1 0-8 0M12 2v2M12 20v2M4.93 4.93l1.41 1.41'
        'M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41'
        'M19.07 4.93l-1.41 1.41',
      );
      var before = await inkOf(tester, still(sun));
      for (var i = 1; i <= 450; i++) {
        final now = await inkOf(tester, worm(sun, icons['menu']!, i / 1000));
        expect(
          now.differenceFrom(before),
          lessThan(0.015),
          reason: 'at ${i / 1000}',
        );
        before = now;
      }
    });

    test('is worked out once for two icons and a plan', () {
      final a = icons['menu']!, b = icons['close']!;
      MorphGeometry build(double lead) =>
          MorphGeometry.build(a, b, IconMorphPlan(headLead: lead));
      final first = build(2);
      expect(build(2), same(first));
      expect(build(2.5), isNot(same(first)));
      expect(MorphGeometry.build(b, a, const IconMorphPlan(headLead: 2)).to, a);
      // Which is no reason to keep every plan that was ever tried.
      for (var i = 0; i < 40; i++) {
        build(3 + i / 100);
      }
      expect(build(2), isNot(same(first)));
    });

    testWidgets('an outline opens with ends that look like its corners', (
      tester,
    ) async {
      // Its corners are round, and it says nothing of ends, for it has none.
      final star = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
        'stroke-linejoin="round"><path d="M3 12c6-1 8-3 9-9 1 6 3 8 9 9-6 1-8 3-9 '
        '9-1-6-3-8-9-9Z"/></svg>',
      );
      final square = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2">'
        '<path d="M4 4h16v16H4Z"/></svg>',
      );
      final heart = icons['heart']!;
      for (final icon in [star, square, icons['outlined']!]) {
        final whole = await inkOf(tester, still(icon));
        for (final painter in [
          worm(icon, heart, 1e-6),
          worm(heart, icon, 1 - 1e-6),
          effectAt(const IconTrimDraw(), icon, 1 - 1e-6),
          effectAt(const IconTrimDraw(reversed: true), icon, 1e-6),
        ]) {
          // A blunt end would leave some twelve pixels of a corner out.
          final ink = await inkOf(tester, painter);
          expect(ink.placesOff(whole), 0);
        }
      }
    });

    testWidgets('a line keeps its own ends as it sets off and as it lands', (
      tester,
    ) async {
      final blunt = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" stroke="red" stroke-width="3">'
        '<path d="M5 12h14"/></svg>',
      );
      final heart = icons['heart']!;
      for (final (a, b) in [(blunt, heart), (heart, blunt)]) {
        for (final (t, end) in [(1e-6, a), (1 - 1e-6, b)]) {
          final there = await inkOf(tester, still(end));
          for (final painter in <CustomPainter>[
            worm(a, b, t),
            ShapeMorphPainter(
              geometry: ShapeMorphGeometry.build(a, b, const ShapeMorphSpec()),
              animation: AlwaysStoppedAnimation<double>(t),
              color: black,
            ),
          ]) {
            final ink = await inkOf(tester, painter);
            expect(ink.differenceFrom(there), lessThan(0.01));
          }
        }
      }
    });

    testWidgets('its line stretches out on the way there and on the way back', (
      tester,
    ) async {
      // There is nothing to see but the line, and it is never any shorter than at
      // the end where it is the shortest. Nor is it on a curve that goes too far.
      final bar = lines('M4 6h7'), other = lines('M12 18h8');
      final dot = lines('M5 5h.01'), far = lines('M19 19h.01');
      for (final (a, b) in [(bar, other), (dot, far)]) {
        final least = (await inkOf(tester, still(a))).amount;
        for (final curve in const <Curve>[
          IconicEase.flight,
          Curves.easeOutBack,
          Curves.easeInBack,
        ]) {
          final plan = IconMorphPlan(curve: curve);
          for (final reverse in [false, true]) {
            var most = 0.0;
            for (var i = 0; i <= 40; i++) {
              final ink = await inkOf(
                tester,
                worm(a, b, i / 40, plan: plan, reverse: reverse),
              );
              expect(ink.amount, greaterThan(0.95 * least), reason: '$curve');
              most = math.max(most, ink.amount);
            }
            expect(most, greaterThan(1.4 * least), reason: '$curve, $reverse');
          }
        }
      }
    });

    testWidgets('one kind of cap dissolves into another', (tester) async {
      final round = lines('M4 6h7');
      final cut = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2">'
        '<path d="M12 18h8"/></svg>',
      );
      for (final (a, b) in [(round, cut), (cut, round)]) {
        for (final (t, icon) in [(0.001, a), (0.999, b)]) {
          final ink = await inkOf(tester, worm(a, b, t));
          final there = await inkOf(tester, still(icon));
          expect(ink.differenceFrom(there), lessThan(0.06));
        }
        final jump = await worstJump(tester, (t) => worm(a, b, t));
        expect(jump, lessThan(0.015));
      }
    });

    testWidgets('its line never stands still while it is on its way', (
      tester,
    ) async {
      // Across a wall chart it goes ten times the width of the icon, and every
      // little move of a finger has to show.
      final far = lines('M2 2h20v2H2v2h20v2H2v2h20v2H2v2h20v2H2v2h20v2H2');
      final dot = lines('M4 20h3');
      var before = await inkOf(tester, worm(dot, far, 0.2), px: 384);
      for (var i = 1; i <= 40; i++) {
        final next = worm(dot, far, 0.2 + i * 1e-4);
        final now = await inkOf(tester, next, px: 384);
        expect(now.distanceFrom(before), inExclusiveRange(1, 60), reason: '$i');
        before = now;
      }
    });

    test('the route is one unbroken line', () {
      final g = MorphGeometry.build(
        icons['menu']!,
        icons['heart']!,
        const IconMorphPlan(),
      );
      expect(g.lSrc, greaterThan(0));
      expect(g.sEntry, greaterThanOrEqualTo(g.lSrc));
      expect(g.lTot, greaterThan(g.sEntry));
      var before = g.pointAt(0);
      final step = g.lTot / 400;
      for (var i = 1; i <= 400; i++) {
        final now = g.pointAt(step * i);
        expect((now - before).distance, lessThan(step * 1.05));
        before = now;
      }
    });

    test('turns gracefully, however close the two lines lie', () {
      final check = lines('M4 12l5 5L20 6'), plus = lines('M5 12h14M12 5v14');
      final down = lines('M6 9l6 6 6-6'), up = lines('M18 15l-6-6-6 6');
      final menu = icons['menu']!, close = icons['close']!;
      final shoulders = lines('M4 21c0-5 3-7 8-7s8 2 8 7');
      final smile = lines('M8 14c2 3 6 3 8 0');
      for (final (from, to, plan) in [
        // The ends of a menu's bar and of a cross all but touch, and the line has
        // to turn right round between them.
        (menu, close, const IconMorphPlan()),
        (close, menu, const IconMorphPlan()),
        (check, close, const IconMorphPlan()),
        (close, check, const IconMorphPlan()),
        (plus, check, const IconMorphPlan()),
        (down, up, const IconMorphPlan()),
        // Leaving downward, with next to nothing below.
        (shoulders, smile, const IconMorphPlan(heroTargetIndex: 0)),
      ]) {
        final g = MorphGeometry.build(from, to, plan);
        const step = 0.05;
        final places = <Offset>[];
        for (var s = g.lSrc; s <= g.sEntry; s += step) {
          final p = g.pointAt(s);
          expect(p.dx, inInclusiveRange(0.5, 23.5));
          expect(p.dy, inInclusiveRange(0.5, 23.5));
          // No turn is so tight that the inside of a line two units wide would close
          // up, but for a hair.
          final a = g.tangentAt(s), b = g.tangentAt(math.min(s + 1, g.sEntry));
          expect(
            math.acos((a.dx * b.dx + a.dy * b.dy).clamp(-1, 1)),
            lessThan(1.2),
            reason: 'at $p',
          );
          places.add(p);
        }
        // Nor does it come back to where it has been.
        for (var i = 0; i < places.length; i++) {
          for (var j = i + 5 ~/ step; j < places.length; j++) {
            expect((places[i] - places[j]).distance, greaterThan(1));
          }
        }
      }
    });

    test('the flight leaves and lands without a corner', () {
      // The joints between the lines and the flight are where a corner would be.
      for (final (a, b) in const [
        ('menu', 'heart'),
        ('heart', 'menu'),
        ('primitives', 'close'),
      ]) {
        final g = MorphGeometry.build(
          icons[a]!,
          icons[b]!,
          const IconMorphPlan(),
        );
        for (final joint in [g.lSrc, g.sEntry]) {
          final before = g.tangentAt(joint - 1e-3);
          final after = g.tangentAt(joint + 1e-3);
          final dot = before.dx * after.dx + before.dy * after.dy;
          expect(dot, greaterThan(0.99), reason: '$a to $b');
        }
      }
    });

    test('a plan that names its lines is obeyed', () {
      final from = lines('M4 6h16M4 12h16M4 18h16');
      final to = lines('M6 6L18 18M18 6L6 18');
      final g = MorphGeometry.build(
        from,
        to,
        const IconMorphPlan(sourceIndex: 0, heroTargetIndex: 1),
      );
      expect(g.sourceHero, same(from.pieces[0]));
      expect(g.targetHero, same(to.pieces[1]));
      expect(g.srcRest, from.pieces.sublist(1));
      expect(g.flips, [to.pieces[0]]);

      final byAnchor = MorphGeometry.build(
        from,
        to,
        const IconMorphPlan(sourceAnchor: Offset(12, 6)),
      );
      expect(byAnchor.sourceHero, same(from.pieces[0]));
    });

    test('a named line leaves from its right, unless it is flipped', () {
      final from = lines('M4 6h16M4 18h16');
      final to = lines('M4 12h16');
      Offset launch(IconMorphPlan plan) {
        final g = MorphGeometry.build(from, to, plan);
        return g.pointAt(g.lSrc);
      }

      expect(launch(const IconMorphPlan(sourceIndex: 0)).dx, 20);
      expect(
        launch(const IconMorphPlan(sourceIndex: 0, flipSource: true)).dx,
        4,
      );
    });

    test('a ring that was named goes round the way it is told', () {
      final ring = lines('M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0Z');
      final bar = lines('M4 20h16');
      const plan = IconMorphPlan(sourceIndex: 0, heroTargetIndex: 0);
      // Which way round a line goes: what it takes in, one way or the other.
      double turn(List<Offset> line) {
        var area = 0.0;
        for (var i = 1; i < line.length; i++) {
          final a = line[i - 1], b = line[i];
          area += a.dx * b.dy - a.dy * b.dx;
        }
        return area;
      }

      final out = MorphGeometry.resolveHeroLines(ring, bar, plan);
      final other = MorphGeometry.resolveHeroLines(
        ring,
        bar,
        plan.copyWith(flipSource: true),
      );
      expect(turn(other.src), closeTo(-turn(out.src), 0.1));
      expect(other.dst, out.dst);

      final into = MorphGeometry.resolveHeroLines(bar, ring, plan);
      final back = MorphGeometry.resolveHeroLines(
        bar,
        ring,
        plan.copyWith(flipTarget: true),
      );
      expect(turn(back.dst), closeTo(-turn(into.dst), 0.1));
      expect(back.src, into.src);
    });

    group('what both icons have stays where it is', () {
      const circle = 'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z';
      final checked = lines('${circle}M8 12l3 3 5-6');
      final paused = lines('${circle}M9.5 8.5v7M14.5 8.5v7');

      testWidgets('while the rest travels, and keeps inside it', (
        tester,
      ) async {
        final ring = await inkOf(tester, still(lines(circle)));
        for (final (a, b) in [(checked, paused), (paused, checked)]) {
          final g = MorphGeometry.build(a, b, const IconMorphPlan());
          expect(g.still, hasLength(1));
          expect(g.travels, isTrue);
          expect(g.srcRest, hasLength(a.pieces.length - 2));
          expect(g.flips, hasLength(b.pieces.length - 2));
          for (var i = 0; i <= 100; i++) {
            final p = g.pointAt(g.lTot * i / 100);
            expect((p - const Offset(12, 12)).distance, lessThan(8));
          }
          for (var i = 0; i <= 20; i++) {
            final ink = await inkOf(tester, worm(a, b, i / 20));
            for (var y = 0; y < 96; y++) {
              for (var x = 0; x < 96; x++) {
                if (ring.at(x, y) == 1) expect(ink.at(x, y), greaterThan(0.9));
              }
            }
          }
        }
      });

      testWidgets('and what is only there in one of them does not wait', (
        tester,
      ) async {
        final plus = lines('M5 12h14M12 5v14'), minus = lines('M5 12h14');
        final whole = (await inkOf(tester, still(plus))).amount;
        final bar = (await inkOf(tester, still(minus))).amount;
        expect(
          MorphGeometry.build(plus, minus, const IconMorphPlan()).travels,
          isFalse,
        );
        for (final (a, b) in [(plus, minus), (minus, plus)]) {
          var before = (await inkOf(tester, worm(a, b, 0))).amount;
          for (var i = 1; i <= 20; i++) {
            final ink = await inkOf(tester, worm(a, b, i / 20));
            // The bar is there throughout, and the rest only grows or only goes.
            expect(ink.at(24, 48), 1);
            expect(ink.at(72, 48), 1);
            expect(
              ink.amount,
              a == plus ? lessThan(before + 0.5) : greaterThan(before - 0.5),
            );
            before = ink.amount;
          }
          final half = (await inkOf(tester, worm(a, b, 0.4))).amount;
          expect(
            (half - bar) / (whole - bar),
            a == plus ? lessThan(0.2) : greaterThan(0.6),
          );
        }
      });

      testWidgets('even if one has only a stretch of it', (tester) async {
        // A padlock's shackle, whose end lifts out of the body.
        const body = 'M5 11h14v10h-14z';
        final locked = lines('${body}M7 11V7a5 5 0 0 1 10 0v4');
        final open = lines('${body}M7 11V7a5 5 0 0 1 9.9-1');
        for (final (a, b) in [(locked, open), (open, locked)]) {
          final g = MorphGeometry.build(a, b, const IconMorphPlan());
          expect(g.travels, isFalse);
          expect(g.gaps, hasLength(1));
          expect([...g.srcRest, ...g.flips], isEmpty);
          final both = await inkOf(tester, still(open));
          for (var i = 0; i <= 20; i++) {
            final ink = await inkOf(tester, worm(a, b, i / 20));
            expect(ink.at(28, 34), closeTo(both.at(28, 34), 0.01));
            expect(ink.at(48, 10), closeTo(both.at(48, 10), 0.01));
          }
        }
      });

      test('unless a plan names it', () {
        final plus = lines('M5 12h14M12 5v14'), minus = lines('M5 12h14');
        final g = MorphGeometry.build(
          plus,
          minus,
          const IconMorphPlan(sourceIndex: 1, heroTargetIndex: 0),
        );
        expect(g.travels, isTrue);
        expect(g.sourceHero, same(plus.pieces[1]));
        expect(g.srcRest, [plus.pieces[0]]);
        expect(g.still, isEmpty);
        // A line that is where it is to go already has no reason to leave.
        final bar = MorphGeometry.build(
          plus,
          minus,
          const IconMorphPlan(sourceIndex: 0, heroTargetIndex: 0),
        );
        expect(bar.travels, isFalse);
        expect(bar.lTot, closeTo(14, 1e-6));
      });
    });

    testWidgets('can show where the line is heading, to tune a plan by', (
      tester,
    ) async {
      final from = icons['menu']!, to = icons['heart']!;
      const plan = IconMorphPlan();
      Future<Ink> ink({required bool debug}) => inkOf(
        tester,
        IconicMorphPainter(
          geom: MorphGeometry.build(from, to, plan),
          plan: plan,
          color: black,
          progress: const AlwaysStoppedAnimation<double>(0.1),
          debugTangents: debug,
        ),
      );
      final plain = await ink(debug: false), marked = await ink(debug: true);
      expect(marked.amount, greaterThan(plain.amount));
    });

    test('left to itself it picks lines worth watching, not dots', () {
      final alert = lines(
        'M12 8v4M12 16h.01M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0',
      );
      final check = lines('M20 6L9 17l-5-5M12 21h.01');
      final g = MorphGeometry.build(alert, check, const IconMorphPlan());
      expect(g.sourceHero.length, greaterThan(20));
      expect(g.targetHero.length, greaterThan(20));
    });

    testWidgets('takes both ends\' stroke widths, or yours', (tester) async {
      final thin = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill="none" stroke="red" '
        'stroke-width="1" d="M2 12h20"/></svg>',
      );
      final thick = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill="none" stroke="red" '
        'stroke-width="3" d="M2 12h20"/></svg>',
      );
      double height(Ink ink) => ink.bounds.height;
      expect(height(await inkOf(tester, worm(thin, thick, 0))), 4);
      expect(
        height(await inkOf(tester, worm(thin, thick, 0.999))),
        closeTo(12, 1),
      );
      expect(
        height(await inkOf(tester, worm(thin, thick, 0, strokeWidth: 2))),
        8,
      );
    });

    testWidgets('every way of leaving and arriving paints', (tester) async {
      for (final exit in MorphExit.values) {
        for (final assemble in MorphAssemble.values) {
          final plan = IconMorphPlan(
            exit: exit,
            assemble: assemble,
            taperFloor: 0.5,
          );
          for (var i = 0; i <= 10; i++) {
            for (final reverse in const [false, true]) {
              final ink = await inkOf(
                tester,
                worm(
                  icons['primitives']!,
                  icons['duotone']!,
                  i / 10,
                  plan: plan,
                  reverse: reverse,
                ),
                px: 48,
              );
              expect(ink.amount, greaterThan(5));
            }
          }
        }
      }
    });

    test('an icon with nothing in it is an error that says which', () {
      expect(
        () => MorphGeometry.build(
          IconGeometry.parse('<svg/>'),
          icons['menu']!,
          const IconMorphPlan(),
        ),
        throwsA(
          isArgumentError.having((e) => '$e', 'message', contains('source')),
        ),
      );
    });

    test('hero lines can be had as points, for an overlay', () {
      final hero = MorphGeometry.resolveHeroLines(
        icons['menu']!,
        icons['close']!,
        const IconMorphPlan(samples: 20),
      );
      expect(hero.src, hasLength(20));
      expect(hero.dst, hasLength(20));
    });

    test('flightCurve joins its ends along their headings', () {
      final f = MorphGeometry.flightCurve(
        const Offset(4, 20),
        const Offset(1, 0),
        const Offset(20, 4),
        const Offset(0, -1),
        runway: 2,
      );
      expect(f.first, const Offset(4, 20));
      expect(f.last, const Offset(20, 4));
      expect(f[1].dy, closeTo(20, 1e-9));
      expect(f[f.length - 2].dx, closeTo(20, 1e-9));
      expect(
        MorphGeometry.flightCurve(
          Offset.zero,
          const Offset(1, 0),
          Offset.zero,
          const Offset(1, 0),
        ),
        [Offset.zero, Offset.zero],
      );
    });
  });

  group('IconMorphPlan', () {
    test('refuses what cannot be flown', () {
      for (final plan in <IconMorphPlan Function()>[
        () => IconMorphPlan(flipStart: 1.2 * 1),
        () => IconMorphPlan(flipStart: -0.1 * 1),
        () => IconMorphPlan(headLead: 0.5 * 1),
        () => IconMorphPlan(samples: 1 * 1),
      ]) {
        expect(plan, throwsAssertionError);
      }
    });

    test('a copy changes only what it is told to', () {
      const plan = IconMorphPlan(flightBow: 0.3, flipTarget: true);
      expect(plan.copyWith(), plan);
      expect(plan.copyWith().hashCode, plan.hashCode);
      expect(plan.copyWith(headLead: 3), isNot(plan));
      expect(plan.copyWith(flightContained: false), isNot(plan));
      expect(plan.copyWith(headLead: 3).flightBow, 0.3);
    });

    test('the engine improves on a flight until you set its numbers', () {
      const plan = IconMorphPlan(heroAnchor: Offset(12, 16));
      expect(plan.flightContained, isTrue);
      expect(plan.copyWith(flightContained: false).flightContained, isFalse);
      for (final own in [
        plan.copyWith(flightLaunch: 1),
        plan.copyWith(flightLand: 1),
        plan.copyWith(flightBow: 0.4),
        plan.copyWith(flightBias: 0.4),
        plan.copyWith(flightRunway: 1),
      ]) {
        expect(own.flightContained, isFalse);
        expect(own.copyWith(flightContained: true).flightContained, isTrue);
      }
      // Which side a flight swings out to is up to you, then.
      double swing(double bow) {
        final g = MorphGeometry.build(
          icons['menu']!,
          icons['heart']!,
          IconMorphPlan(flightBow: bow, sourceIndex: 0, heroTargetIndex: 0),
        );
        final from = g.pointAt(g.lSrc), way = g.pointAt(g.sEntry) - from;
        final mid = g.pointAt((g.lSrc + g.sEntry) / 2) - from;
        return (way.dx * mid.dy - way.dy * mid.dx) / way.distanceSquared;
      }

      expect(swing(0.6) - swing(0), greaterThan(0.1));
      expect(swing(-0.6) - swing(0), lessThan(-0.1));
    });

    test('every setting counts when plans are compared, and copies', () {
      const plan = IconMorphPlan();
      final all = <IconMorphPlan>{
        plan,
        plan.copyWith(duration: Duration.zero),
        plan.copyWith(curve: Curves.linear),
        plan.copyWith(samples: 9),
        plan.copyWith(heroAnchor: Offset.zero),
        plan.copyWith(heroTargetIndex: 9),
        plan.copyWith(sourceAnchor: Offset.zero),
        plan.copyWith(sourceIndex: 9),
        plan.copyWith(flightLaunch: 9),
        plan.copyWith(flightLand: 9),
        plan.copyWith(flightBow: 9),
        plan.copyWith(flightBias: 9),
        plan.copyWith(flightRunway: 9),
        plan.copyWith(flightContained: false),
        plan.copyWith(headLead: 9),
        plan.copyWith(headFade: 9),
        plan.copyWith(flipStart: 0.9),
        plan.copyWith(flipStagger: 9),
        plan.copyWith(exitTaper: 9),
        plan.copyWith(exitFade: 9),
        plan.copyWith(assembleFade: 9),
        plan.copyWith(taperFloor: 9),
        plan.copyWith(assembleTaper: 9),
        plan.copyWith(perspective: 9),
        plan.copyWith(assemble: MorphAssemble.scale),
        plan.copyWith(exit: MorphExit.fade),
        plan.copyWith(flipSource: true),
        plan.copyWith(flipTarget: true),
      };
      expect(all, hasLength(28), reason: 'the plan, and its 27 settings');
    });

    test('knows whether anything in it says which lines travel', () {
      expect(const IconMorphPlan().choosesHeroes, isTrue);
      expect(const IconMorphPlan(flightBow: 0.2).choosesHeroes, isTrue);
      expect(const IconMorphPlan(heroTargetIndex: 0).choosesHeroes, isFalse);
      expect(const IconMorphPlan(flipSource: true).choosesHeroes, isFalse);
      expect(
        const IconMorphPlan(sourceAnchor: Offset(1, 1)).choosesHeroes,
        isFalse,
      );
    });
  });

  group('PathMorph', () {
    test('resampling keeps the ends and spaces the rest', () {
      final c = lines('M4 4H20V20').contours.single;
      final p = PathMorph.resampleContour(c, 5);
      expect(p, const [
        Offset(4, 4),
        Offset(12, 4),
        Offset(20, 4),
        Offset(20, 12),
        Offset(20, 20),
      ]);
      expect(PathMorph.resamplePolyline(c.points, c.cumLength, 5).last, p.last);
      expect(PathMorph.resamplePolyline(const [], const [], 3), [
        Offset.zero,
        Offset.zero,
        Offset.zero,
      ]);
      expect(PathMorph.resamplePolyline(c.points, c.cumLength, 1), [p.first]);
    });

    test('flattening strings the whole icon together', () {
      final g = lines('M0 0H10M0 5H10');
      final p = PathMorph.flatten(g, 5);
      expect(p.first, Offset.zero);
      expect(p.last, const Offset(10, 5));
      expect(p[1], const Offset(5, 0));
      expect(p[3], const Offset(5, 5));
    });

    test('alignTo turns a line round when that is the shorter way', () {
      const a = [Offset(0, 0), Offset(10, 0)];
      const b = [Offset(10, 1), Offset(0, 1)];
      expect(PathMorph.alignTo(a, b), b.reversed);
      expect(PathMorph.alignTo(a, a), a);
      expect(PathMorph.alignTo(a, const [Offset.zero]), const [Offset.zero]);
    });

    test('trimming, centroid and a repeatable scatter', () {
      final c = lines('M0 0H10').contours.single;
      expect(PathMorph.trimmedContour(c, 0.5).getBounds().right, 5);
      expect(PathMorph.trimmedRange(c, 0.2, 0.5).getBounds().left, 2);
      expect(PathMorph.trimmedRange(c, 0.5, 0.5).getBounds(), Rect.zero);
      expect(
        PathMorph.centroid(const [Offset(0, 0), Offset(4, 2)]),
        const Offset(2, 1),
      );
      for (var i = 0; i < 50; i++) {
        final h = PathMorph.hash01(i);
        expect(h, inInclusiveRange(0, 1));
        expect(PathMorph.hash01(i), h);
      }
    });
  });

  group('Projector3D', () {
    const projector = Projector3D();

    test('facing forward it changes nothing', () {
      final p = projector.project(const Offset(20, 7), 0, 12);
      expect(p.dx, closeTo(20, 1e-9));
      expect(p.dy, closeTo(7, 1e-9));
      final b =
          projector
              .projectPolyline(
                const [Offset(4, 12), Offset(12, 4), Offset(20, 12)],
                0,
                12,
              )
              .getBounds();
      expect((b.left, b.right), (4, 20));
      final ring = projector.projectPolyline(
        const [Offset(4, 12), Offset(12, 4), Offset(20, 12)],
        0,
        12,
        closed: true,
      );
      expect(ring.computeMetrics().single.isClosed, isTrue);
    });

    test('edge-on it folds onto its axis, whichever that is', () {
      final v = projector.project(const Offset(24, 12), math.pi / 2, 12);
      expect(v.dx, closeTo(12, 1e-9));
      expect(v.dy, closeTo(12, 1e-9));
      final h = const Projector3D(
        axis: Spin3DAxis.horizontal,
      ).project(const Offset(12, 24), math.pi / 2, 12);
      expect(h.dy, closeTo(12, 1e-9));
    });
  });
}
