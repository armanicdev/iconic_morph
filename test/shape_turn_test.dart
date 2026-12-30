import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph/src/morph/shape_turn.dart';

import 'support/render.dart';

/// What becomes of an icon that is the other one after a quarter turn.
void main() {
  IconGeometry read(String attributes, String d) => IconGeometry.parse(
    '<svg viewBox="0 0 24 24" $attributes><path d="$d"/></svg>',
  );
  IconGeometry lines(String d) =>
      read('fill="none" stroke="red" stroke-width="2"', d);
  IconGeometry solid(String d) => read('fill="red"', d);

  /// The point it turns about and which way that is, or null if it does not turn.
  (Offset, bool)? turn(String from, String to, {double tolerance = 0.25}) {
    final turn = IconTurn.find(lines(from).pieces, lines(to).pieces, tolerance);
    return turn == null ? null : (turn.about, turn.isClockwise);
  }

  Matcher isTurn(double x, double y, {required bool isClockwise}) =>
      isA<(Offset, bool)>()
          .having((turn) => turn.$2, 'clockwise', isClockwise)
          .having(
            (turn) => turn.$1,
            'about',
            within(distance: 0.01, from: Offset(x, y)),
          );

  const right = 'M4 12h16M14 6l6 6l-6 6';
  const down = 'M12 4v16M18 14l-6 6l-6-6';
  const left = 'M20 12h-16M10 18l-6-6l6-6';

  group('it is found', () {
    test('whichever way it goes', () {
      expect(turn(right, down), isTurn(12, 12, isClockwise: true));
      expect(turn(down, right), isTurn(12, 12, isClockwise: false));
      expect(turn(down, left), isTurn(12, 12, isClockwise: true));
    });

    test('however its lines are drawn, and in whatever order', () {
      for (final other in const [
        'M18 14l-6 6l-6-6M12 4v16',
        'M6 14l6 6l6-6M12 20v-16',
      ]) {
        expect(turn(right, other), isTurn(12, 12, isClockwise: true));
      }
    });

    test('about wherever it has to be', () {
      // A small one that has gone to another corner.
      expect(
        turn('M4 5h6M8 3l2 2l-2 2', 'M17 4v6M19 8l-2 2l-2-2'),
        isTurn(11, 11, isClockwise: true),
      );
      // A line on the left gets to the top by way of the corner between them, or round
      // the middle of the icon. An arrow would tell.
      expect(turn('M4 4v16', 'M4 4h16'), isTurn(12, 12, isClockwise: true));
      expect(turn('M4 4h16', 'M4 4v16'), isTurn(12, 12, isClockwise: false));
      // If it does not matter it turns the way a clock does.
      expect(turn('M4 12h16', 'M12 4v16'), isTurn(12, 12, isClockwise: true));
    });

    test('give or take a little', () {
      const longer = 'M12 3.5v16.5M18 14l-6 6l-6-6';
      expect(turn(right, longer), isNull);
      expect(turn(right, longer, tolerance: 1), isNotNull);
    });
  });

  test('it is all there is to it, or there is none', () {
    for (final (from, to) in const [
      (right, right),
      // Half a turn, and no more than the shaft of it.
      (right, left),
      (right, 'M12 4v16'),
      // Another shape, and another size.
      (right, 'M12 4v16M16 14l-4 6l-4-6'),
      ('M4 12h16', 'M12 9v6'),
      // A knob does not turn. It moves.
      (
        'M8 9a3 3 0 1 0 0 6a3 3 0 1 0 0-6z',
        'M16 9a3 3 0 1 0 0 6a3 3 0 1 0 0-6z',
      ),
    ]) {
      expect(turn(from, to), isNull, reason: '$from, $to');
    }
    expect(IconTurn.find(const [], const [], 1), isNull);
  });

  group('all of it turns as one', () {
    const spec = ShapeMorphSpec(curve: Curves.linear);
    ShapeMorphPainter shape(IconGeometry a, IconGeometry b, double t) =>
        ShapeMorphPainter(
          geometry: ShapeMorphGeometry.build(a, b, spec),
          spec: spec,
          animation: AlwaysStoppedAnimation<double>(t),
          color: black,
        );

    /// [icon] turned by a share [t] of a quarter.
    CustomPainter turned(IconGeometry icon, double t) => Drawing((canvas) {
      canvas
        ..translate(12, 12)
        ..rotate(t * math.pi / 2)
        ..translate(-12, -12);
      icon.paint(canvas, icon.pen(black));
    });

    testWidgets('a line or a solid', (tester) async {
      for (final (a, b) in [
        (lines(right), lines(down)),
        (
          solid('M4 11h12v-5l6 6l-6 6v-5h-12z'),
          solid('M13 4v12h5l-6 6l-6-6h5v-12z'),
        ),
      ]) {
        final g = ShapeMorphGeometry.build(a, b, spec);
        expect(g.pairs, hasLength(a.pieces.length));
        expect([...g.exits, ...g.enters, ...g.still], isEmpty);
        for (final t in const [0.0, 0.001, 0.3, 0.5, 0.8, 1.0]) {
          final ink = await inkOf(tester, shape(a, b, t));
          final due = await inkOf(tester, turned(a, t));
          expect(ink.differenceFrom(due), lessThan(0.01), reason: '$t');
        }
        // A painter of its own is told which point is which.
        for (final pair in g.pairs) {
          for (var i = 0; i < pair.from.length; i++) {
            final from = pair.from[i] - const Offset(12, 12);
            expect(
              pair.to[i] - const Offset(12, 12),
              within(distance: 0.01, from: Offset(-from.dy, from.dx)),
            );
          }
        }
      }
    });

    testWidgets('and bends into what is a little different', (tester) async {
      final a = lines(right);
      final b = lines('M12 3.2v16M18.6 13.2l-6.6 6l-6.6-6');
      expect(await worstJump(tester, (t) => shape(a, b, t)), lessThan(0.02));
      final ink = await inkOf(tester, shape(a, b, 0.5));
      final due = await inkOf(tester, turned(a, 0.5));
      expect(ink.differenceFrom(due), inExclusiveRange(0.05, 0.3));
      for (final (t, icon) in [(0.0, a), (1.0, b)]) {
        final ink = await inkOf(tester, shape(a, b, t));
        expect(ink.differenceFrom(await inkOf(tester, still(icon))), 0);
      }
    });

    testWidgets('while what holds still does', (tester) async {
      const frame = 'M3 3h18v18h-18z';
      const mark = 'M10 8l4 4l-4 4';
      final a = lines('$frame$mark'), b = lines('${frame}M8 10l4 4l4-4');
      final g = ShapeMorphGeometry.build(a, b, spec);
      expect((g.still.length, g.pairs.length), (1, 1));
      final ink = await inkOf(tester, shape(a, b, 0.5));
      final due = await inkOf(tester, turned(lines(mark), 0.5));
      final around = await inkOf(tester, still(lines(frame)));
      // Neither gets in the way of the other.
      expect(ink.amount, closeTo(due.amount + around.amount, 2));
      expect(
        ink.distanceFrom(due),
        closeTo(around.amount, 0.02 * around.amount),
      );
    });
  });
}
