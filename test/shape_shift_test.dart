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

  test('a solid is known by its edges, whichever way they run', () {
    expect(
      shift(arrow, 'M5 13h9v-4l7 6-7 6v-4h-9z'),
      within(distance: 0.01, from: const Offset(2, 3)),
    );
    expect(
      shift(arrow, 'M5 17v-4h9v-4l7 6-7 6v-4z'),
      within(distance: 0.01, from: const Offset(2, 3)),
    );
    expect(
      shift(arrow, 'M21 15l-7 6v-4h-9v-4h9v-4z'),
      within(distance: 0.01, from: const Offset(2, 3)),
    );
  });

  test('not all of it has to be there', () {
    // With a shaft that is shorter, and without one.
    for (final d in const ['M8 13h4v-4l7 6-7 6v-4h-4z', 'M12 9l7 6-7 6z']) {
      expect(
        shift(arrow, d),
        within(distance: 0.01, from: const Offset(0, 3)),
        reason: d,
      );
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
    expect(found.by, within(distance: 0.01, from: const Offset(1, 1)));
    expect(found.parts, hasLength(4));
    final whole = solid('$arrow$dots');
    for (final (i, part) in found.parts.indexed) {
      expect(
        part.centroid - found.originOf(part).centroid,
        within(distance: 0.01, from: const Offset(1, 1)),
      );
      expect(
        found.originOf(part).centroid,
        within(distance: 0.01, from: whole[i].centroid),
      );
    }
  });

  test('an arrow is not taken for a second head in front of it', () {
    // Most of it lies on itself however far it goes the way it points.
    expect(
      shift(
        'M3 10h9v-4l7 6-7 6v-4h-9z',
        'M3 10h4v-4l7 6-7 6v-4h-4zM12.6 6l7 6-7 6v-4l2-2-2-2z',
      ),
      within(distance: 0.01, from: const Offset(-5, 0)),
    );
  });

  test('there is none if it is far, or nowhere, or where it was', () {
    expect(shift(arrow, arrow), isNull);
    expect(shift('M2 2h6v4h-6z', 'M14 14h6v4h-6z'), isNull);
    expect(shift(arrow, 'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18z'), isNull);
    expect(IconShift.find(const [], solid(arrow), (2, 2)), isNull);
    expect(IconShift.find(solid(arrow), const [], (2, 2)), isNull);
  });
}
