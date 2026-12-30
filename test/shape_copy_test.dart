import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph/src/morph/shape_copy.dart';

/// How one icon is found in another as a whole.
void main() {
  List<IconPiece> read(String attributes, List<String> shapes) =>
      IconGeometry.parse(
        '<svg viewBox="0 0 24 24" $attributes>${shapes.join()}</svg>',
      ).pieces;
  List<IconPiece> lines(List<String> all) => read(
    'fill="none" stroke="red" stroke-width="2"',
    [for (final d in all) '<path d="$d"/>'],
  );
  List<IconPiece> solids(List<String> all) => read(
    'fill="red" fill-rule="evenodd"',
    [for (final d in all) '<path d="$d"/>'],
  );

  /// Which is which, by where they are in either list.
  Set<(int, int)> copies(List<IconPiece> from, List<IconPiece> to) => {
    for (final (a, b) in IconCopy.find(from, to))
      (from.indexOf(a), to.indexOf(b)),
  };
  void expectBothWays(
    List<IconPiece> from,
    List<IconPiece> to,
    Set<(int, int)> pairs, {
    String? reason,
  }) {
    expect(copies(from, to), pairs, reason: reason);
    expect(copies(to, from), {
      for (final (i, j) in pairs) (j, i),
    }, reason: 'back: $reason');
  }

  const frame = 'M2 2h20v20h-20z';
  // A house, and that at three fifths of its size, about the middle.
  const house = ['M4 11l8-8l8 8v10h-16z', 'M9 21v-7h6v7'];
  const small = [
    'M7.2 11.4l4.8-4.8l4.8 4.8v6h-9.6z',
    'M10.2 17.4v-4.2h3.6v4.2',
  ];

  test('at another size, and in another place', () {
    final whole = lines(house);
    expectBothWays(whole, lines([frame, ...small]), {(0, 1), (1, 2)});
    // Whatever else is there may come first, or last.
    expectBothWays(whole, lines([small[1], frame, small[0]]), {(0, 2), (1, 0)});
  });

  test('however its lines are drawn', () {
    // The other way round, from another corner, and from the other end.
    final turned = lines([
      frame,
      'M16.8 11.4l-4.8-4.8l-4.8 4.8v6h9.6z',
      'M13.8 17.4v-4.2h-3.6v4.2',
    ]);
    expectBothWays(lines(house), turned, {(0, 1), (1, 2)});
    // A shape that is not the same from all sides, from each corner of it.
    const corners = [(4, 4), (20, 4), (20, 9), (9, 20), (4, 20)];
    for (var k = 0; k < corners.length; k++) {
      for (final step in const [1, -1]) {
        final d = [
          for (var i = 0; i < corners.length; i++)
            corners[(k + step * i) % corners.length],
        ].map((p) => '${p.$1 / 2 + 1},${p.$2 / 2 + 2}').join('L');
        expectBothWays(lines(['M4 4H20V9L9 20H4z']), lines([frame, 'M${d}z']), {
          (0, 1),
        }, reason: 'from $k by $step');
      }
    }
  });

  test('with its details a little off, by its own measure', () {
    // Where they would be is at 17.4. A small icon is drawn anew, and not to scale.
    List<IconPiece> withDoor(double by) =>
        lines([frame, small[0], 'M10.2 ${17.4 + by}v-4.2h3.6v4.2']);
    expectBothWays(lines(house), withDoor(-1.2), {(0, 1), (1, 2)});
    // That is no longer the same door, and without one it is not the same house.
    expectBothWays(lines(house), withDoor(-2.4), {});
  });

  test('without a detail, but not without a good part of it', () {
    String bar(num x, num length) => 'M$x 4v$length';
    // One in ten is missing, and then one in five.
    final most = lines([bar(4, 16), bar(12, 14), bar(20, 3)]);
    final less = lines([bar(4, 13), bar(12, 11), bar(20, 6)]);
    expectBothWays(most, lines([frame, 'M8 7v8', 'M12 7v7']), {(0, 1), (1, 2)});
    expectBothWays(less, lines([frame, 'M8 7v6.5', 'M12 7v5.5']), {});
    // A single part has to be all of it. Anything is like something.
    expectBothWays(
      lines(['M4 4l16 16', 'M20 4h-6']),
      lines([frame, 'M8 8l8 8', 'M12 3a5 5 0 0 1 5 5']),
      {},
    );
  });

  test('not too small, and not out of proportion', () {
    String square(double size) =>
        'M${12 - size / 2} ${12 - size / 2}h${size}v${size}h-${size}z';
    final icon = solids([square(16)]);
    const bar = 'M2 2h20v1h-20z';
    expectBothWays(icon, solids([bar, square(16 * 0.36)]), {(0, 1)});
    expectBothWays(icon, solids([bar, square(16 * 0.26)]), {});
    // Not the same shape, nor the same with another hole in it, or with none.
    expectBothWays(icon, solids([bar, 'M12 6l5 9h-10z']), {});
    // A bracket is not the other bracket.
    expectBothWays(
      lines(['M9 4q6 8 0 16']),
      lines(['M1 1h22', 'M15 4q-6 8 0 16']),
      {},
    );
    final ring = solids(['${square(16)}${square(12)}']);
    expectBothWays(ring, solids([bar, '${square(8)}${square(6)}']), {(0, 1)});
    expectBothWays(ring, solids([bar, '${square(8)}${square(1)}']), {});
    expectBothWays(
      solids(['${square(16)}${square(3)}']),
      solids([bar, square(8)]),
      {},
    );
  });

  test('with a dot where there was no room for a ring', () {
    final percent = lines([
      'M19 5L5 19',
      'M6.5 4a2.5 2.5 0 1 0 0 5a2.5 2.5 0 1 0 0-5z',
      'M17.5 15a2.5 2.5 0 1 0 0 5a2.5 2.5 0 1 0 0-5z',
    ]);
    final framed = lines([
      frame,
      'M9.4 9.4h.01',
      'M14.6 14.6h.01',
      'M15 9l-6 6',
    ]);
    expectBothWays(percent, framed, {(0, 3), (1, 1), (2, 2)});
    // But no line is a dot, only because there is one where it would be.
    expectBothWays(
      lines(['M12 19h.01', 'M9 16a4 4 0 0 1 6 0', 'M6 12.5a8 8 0 0 1 12 0']),
      lines([frame, 'M12 13.6h.01', 'M9 12.25a4 4 0 0 1 6 0']),
      {},
    );
  });

  test('only if it is as strong', () {
    final icon = read('fill="red"', ['<path d="M4 4h16v16h-16z"/>']);
    for (final (opacity, pairs) in [
      ('1', {(0, 1)}),
      ('.5', <(int, int)>{}),
    ]) {
      expectBothWays(
        icon,
        read('fill="red"', [
          '<path d="M1 1h2v22h-2z"/>',
          '<path opacity="$opacity" d="M8 8h8v8h-8z"/>',
        ]),
        pairs,
      );
    }
  });

  group('if it is there twice,', () {
    const arrow = 'M4 10h8v-4l6 6l-6 6v-4h-8z';
    String copy(double x, double y) => 'M$x ${y}h4v-2l3 3l-3 3v-2h-4z';

    test('it is the nearer one', () {
      expectBothWays(solids([arrow]), solids([copy(8, 11), copy(16, 2)]), {
        (0, 0),
      });
      expectBothWays(solids([arrow]), solids([copy(16, 2), copy(8, 11)]), {
        (0, 1),
      });
    });

    test('and of two as near, it is neither', () {
      expectBothWays(solids([arrow]), solids([copy(7, 6), copy(7, 16)]), {});
      // Four tiles, and nine that are not all of a size. Whichever corner one looks
      // at, the four there are as good as those of any other.
      String tile(double x, double y, double w, double h) =>
          'M$x ${y}h${w}v${h}h-${w}z';
      expectBothWays(
        solids([
          for (final y in const [3.0, 13.0])
            for (final x in const [2.0, 13.0]) tile(x, y, 9, 8),
        ]),
        solids([
          for (final (y, h) in const [(3.0, 5.0), (10.0, 4.0), (16.0, 5.0)])
            for (final (x, w) in const [(2.0, 5.5), (9.5, 5.0), (16.5, 5.5)])
              tile(x, y, w, h),
        ]),
        {},
      );
    });

    test('and the one that has more of it is the better one', () {
      expectBothWays(
        lines(house),
        lines([
          'M9 8l3-3l3 3v3.75h-6z', // a roof with no door
          'M4.8 15.6l4.8-4.8l4.8 4.8v6h-9.6z',
          'M7.8 21.6v-4.2h3.6v4.2',
        ]),
        {(0, 1), (1, 2)},
      );
    });
  });

  test('a frame is not the icon in it', () {
    String square(double size) {
      final side = size - 2, at = 12 - size / 2;
      return 'M${at + 1} ${at}h${side}a1 1 0 0 1 1 1v${side}a1 1 0 0 1-1 1'
          'h${-side}a1 1 0 0 1-1-1v${-side}a1 1 0 0 1 1-1z';
    }

    // Though it is nearer to it.
    final stop = lines([square(12)]);
    expectBothWays(stop, lines([square(18), square(6)]), {(0, 1)});
    expectBothWays(stop, lines([square(18), 'M9 12h6']), {});
    // It may be the icon all the same, with something new in it.
    expectBothWays(stop, lines([square(13), 'M9 12h6']), {(0, 0)});
  });

  test('whatever is round is not like each other for that', () {
    String ring(double r) =>
        'M${12 - r} 12a$r $r 0 1 0 ${2 * r} 0a$r $r 0 1 0 ${-2 * r} 0z';
    const bar = 'M1 1h22';
    // An egg, a yolk, and half an egg cup.
    const egg = 'M12 3c-4 0-7 6-7 10a7 7 0 0 0 14 0c0-4-3-10-7-10z';
    expectBothWays(lines([egg]), lines([bar, ring(4)]), {});
    expectBothWays(lines([ring(7)]), lines([bar, ring(4)]), {(0, 1)});
    const small = 'M12 7.5c-2 0-3.5 3-3.5 5a3.5 3.5 0 0 0 7 0c0-2-1.5-5-3.5-5z';
    expectBothWays(lines([egg]), lines([bar, small]), {(0, 1)});
  });

  test('nothing is in nothing', () {
    expect(copies(const [], lines(house)), isEmpty);
    expect(copies(lines(house), const []), isEmpty);
  });
}
