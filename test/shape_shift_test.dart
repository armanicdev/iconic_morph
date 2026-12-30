import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph/src/morph/shape_shift.dart';

void main() {
  List<IconPiece> solid(String d) =>
      IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="red"><path d="$d"/></svg>',
      ).pieces;
  Offset? shift(String from, String to) =>
      IconShift.find(solid(from), solid(to), (2, 2))?.by;

  // A block arrow, and what there is of it apart from its head.
  const arrow = 'M3 10h9v-4l7 6-7 6v-4h-9z';

  Matcher isAt(double x, double y) =>
      within(distance: 0.01, from: Offset(x, y));

  test('a solid is known by its edges, whichever way they run', () {
    for (final d in const [
      'M5 13h9v-4l7 6-7 6v-4h-9z',
      'M5 17v-4h9v-4l7 6-7 6v-4z',
      'M21 15l-7 6v-4h-9v-4h9v-4z',
      'M5 17h9v4l7-6-7-6v4h-9z',
      'M14 9v4h-9v4h9v4l7-6z',
    ]) {
      expect(shift(arrow, d), isAt(2, 3), reason: d);
      expect(shift(d, arrow), isAt(-2, -3), reason: d);
    }
    // And one that has next to nothing but upright ones.
    expect(shift('M4 3h1v18h-1z', 'M7 3h-1v18h1z'), isAt(2, 0));
  });

  test('it is the one that is just like it', () {
    // A long bar has room for all of a short one, but no edge that is as long.
    const bar = 'M3 7h6v2h-6z';
    expect(shift(bar, 'M0 9h6v2h-6zM3 11h10v2h-10z'), isAt(-3, 2));
    // And an edge that is as long but runs another way is none.
    expect(shift(bar, 'M2 6h6v2h-6zM5 3h6v2h-4v4h-2z'), isAt(-1, -1));
    // That of a chevron, among another one and an arrow, is not the likeliest.
    expect(
      shift(
        'M8 4l5 5-5 5v-3l2-2-2-2z',
        'M12 5l5 5-5 5v-3l2-2-2-2zM10 5l5 5-5 5v-3l2-2-2-2z'
            'M2 8h8v-3l5 5-5 5v-3h-8z',
      ),
      isAt(4, 1),
    );
  });

  test('not all of it has to be there', () {
    // With a shaft that is shorter, and without one.
    for (final d in const ['M8 13h4v-4l7 6-7 6v-4h-4z', 'M12 9l7 6-7 6z']) {
      expect(shift(arrow, d), isAt(0, 3), reason: d);
    }
  });

  test('all go the same way', () {
    const dots = 'M4 4h2v2h-2zM9 4h2v2h-2zM14 4h2v2h-2z';
    final found =
        IconShift.find(
          solid('$arrow$dots'),
          solid('M4 11h9v-4l7 6-7 6v-4h-9zM5 5h2v2h-2zM10 5h2v2h-2z'),
          (2, 2),
        )!;
    expect(found.by, isAt(1, 1));
    expect(found.parts, hasLength(4));
    final whole = solid('$arrow$dots');
    for (final (i, part) in found.parts.indexed) {
      expect(part.centroid - found.originOf(part).centroid, isAt(1, 1));
      expect(
        found.originOf(part).centroid,
        within(distance: 0.01, from: whole[i].centroid),
      );
    }
  });

  test('it is the way that lines up the most', () {
    // Of a block and two pins on it, one goes to the left and the other to the right.
    // The pins have more of the edges, but there is next to nothing to them.
    String icon(int block, int pins) =>
        'M$block 12h12v9h-12zM$pins 2h1v8h-1zM${pins + 9} 2h1v8h-1z';
    expect(shift(icon(6, 7), icon(4, 10)), isAt(-2, 0));
    // A chevron has one leg in common with another that points elsewhere, and that
    // from end to end.
    expect(
      shift('M4 7l8 8l8-8l1 1l-9 9l-9-9z', 'M7 4l8 8l-8 8l1 1l9-9l-9-9z'),
      isAt(-4, 4),
    );
  });

  test('of two that are as good as each other it is neither', () {
    expect(
      shift(
        'M3 7h18v2h-18zM3 15h18v2h-18z',
        'M3 3h18v2h-18zM3 11h18v2h-18zM3 19h18v2h-18z',
      ),
      isNull,
    );
    // Unless they are all but the same: a frame that is a little larger.
    String frame(int from, int size) {
      final side = size - 4;
      return 'M${from + 2} ${from}h${side}a2 2 0 0 1 2 2v${side}a2 2 0 0 1-2 2'
          'h-${side}a2 2 0 0 1-2-2v-${side}a2 2 0 0 1 2-2z'
          'M${from + 2} ${from + 2}v${side}h${side}v-${side}z';
    }

    final by = shift(frame(4, 16), frame(3, 18))!;
    expect(by.dx.abs(), closeTo(1, 0.01));
    expect(by.dy.abs(), closeTo(1, 0.01));
  });

  test('there is none if it is far, or nowhere, or where it was', () {
    expect(shift(arrow, arrow), isNull);
    expect(shift('M2 2h6v4h-6z', 'M14 14h6v4h-6z'), isNull);
    expect(shift(arrow, 'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18z'), isNull);
    expect(IconShift.find(const [], solid(arrow), (2, 2)), isNull);
    expect(IconShift.find(solid(arrow), const [], (2, 2)), isNull);
  });
}
