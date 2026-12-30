import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph/src/icon_contour.dart';
import 'package:iconic_morph/src/morph/shape_ink.dart';
import 'package:iconic_morph/src/polybezier.dart';

Float64List _joints(List<double> xy) => Float64List.fromList(xy);

Float64List _box(double left, double top, double right, double bottom) =>
    _joints([left, top, right, top, right, bottom, left, bottom]);

Float64List _disc(double x, double y, double r) => _joints([
  for (var i = 0; i < 48; i++) ...[
    x + r * math.cos(i * math.pi / 24),
    y + r * math.sin(i * math.pi / 24),
  ],
]);

InkMap _solid(List<Float64List> contours, {bool evenOdd = false}) =>
    InkMap.within(contours, evenOdd: evenOdd);

void main() {
  test('ink is measured in square units', () {
    expect(_solid([_box(4, 4, 20, 10)]).area, closeTo(96, 0.01));
    expect(_solid([_disc(12, 12, 9)]).area, closeTo(81 * math.pi, 2));
    // A bar half a unit high, which lies between two of the lines across.
    expect(_solid([_box(2, 11.8, 22, 12.2)]).area, closeTo(8, 5));
  });

  test('a hole is one by either rule', () {
    final wall = _box(2, 2, 22, 22), window = _box(8, 8, 16, 16);
    final turned = _joints([8, 8, 8, 16, 16, 16, 16, 8]);
    expect(_solid([wall, window], evenOdd: true).area, closeTo(336, 0.01));
    expect(_solid([wall, turned]).area, closeTo(336, 0.01));
    expect(_solid([wall, window]).area, closeTo(400, 0.01));
  });

  test('a line covers its width, its corners and its ends', () {
    InkMap line(StrokeCap cap, {bool isClosed = false}) => InkMap.along(
      [
        (
          _joints([
            4,
            4,
            20,
            4,
            20,
            20,
            4,
            20,
            if (isClosed) ...[4, 4],
          ]),
          isClosed,
        ),
      ],
      2,
      cap,
    );
    // Three sides of 16 at a width of 2, less what they share at the corners.
    expect(line(StrokeCap.butt).area, closeTo(96, 2));
    expect(line(StrokeCap.square).area, closeTo(100, 2));
    expect(line(StrokeCap.round).area, closeTo(96 + math.pi, 2));
    expect(line(StrokeCap.butt, isClosed: true).area, closeTo(128, 2));
    // A dot is all ends.
    final dot = InkMap.along(
      [
        (_joints([12, 12, 12, 12]), false),
      ],
      4,
      StrokeCap.round,
    );
    expect(dot.area, closeTo(4 * math.pi, 0.5));
  });

  test('what two have in common, together and apart', () {
    final a = _solid([_box(2, 2, 14, 14)]), b = _solid([_box(8, 8, 20, 20)]);
    expect((a & b).area, closeTo(36, 0.01));
    expect((a | b).area, closeTo(252, 0.01));
    expect((a - b).area, closeTo(108, 0.01));
    expect(a.sharedWith(b), closeTo(36, 0.01));
  });

  test('edges are shared if they are close, whichever side the ink is on', () {
    final wall = _box(2, 2, 22, 22), window = _box(8, 8, 16, 16);
    final frame = _solid([wall, window], evenOdd: true);
    expect(_solid([wall]).edgeSharedWith(frame), 1);
    expect(_solid([window]).edgeSharedWith(frame), 1);
    expect(frame.edgeSharedWith(_solid([wall])), closeTo(80 / 112, 0.03));
    expect(_solid([_box(5, 5, 19, 19)]).edgeSharedWith(frame), 0);
    // Where two strips meet there is none.
    final strips = _solid([_box(2, 2, 12, 22), _box(12, 2, 22, 22)]);
    expect(strips.edgeSharedWith(_solid([wall])), 1);
  });

  test('it all adds up, whatever is drawn', () {
    final random = math.Random(7);
    double some() => 30 * random.nextDouble() - 3; // beyond the icon as well
    Float64List corners(int n) => _joints([
      for (var i = 0; i < 2 * n; i++)
        // Every so often two in a row are level, or right on a line.
        random.nextInt(4) == 0 ? some().roundToDouble() / 4 : some(),
    ]);
    InkMap scribble() {
      final n = 1 + random.nextInt(4);
      final shapes = <Float64List>[
        for (var i = 0; i < n; i++) corners(3 + random.nextInt(20)),
      ];
      return random.nextBool()
          ? _solid(shapes, evenOdd: random.nextBool())
          : InkMap.along(
            [for (final xy in shapes) (xy, random.nextBool())],
            4 * random.nextDouble(),
            StrokeCap.values[random.nextInt(3)],
          );
    }

    for (var i = 0; i < 2000; i++) {
      final a = scribble(), b = scribble();
      final both = (a & b).area, any = (a | b).area;
      expect(any + both, closeTo(a.area + b.area, 3), reason: '$i');
      expect((a - b).area + both, closeTo(a.area, 3), reason: '$i');
      expect(a.sharedWith(b), closeTo(both, 3), reason: '$i');
      expect(a.edgeSharedWith(b), inInclusiveRange(0, 1), reason: '$i');
    }
  });

  group('kin', () {
    List<IconPiece> read(String attributes, String shapes) =>
        IconGeometry.parse(
          '<svg viewBox="0 0 24 24" $attributes>$shapes</svg>',
        ).pieces;
    String paths(List<String> all) =>
        [for (final d in all) '<path d="$d"/>'].join();
    List<IconPiece> lines(List<String> all) =>
        read('fill="none" stroke="red" stroke-width="2"', paths(all));
    List<IconPiece> solids(List<String> all) =>
        read('fill="red" fill-rule="evenodd"', paths(all));

    List<Kin> among(
      List<IconPiece> from,
      List<IconPiece> to, {
      double least = 0.7,
      Set<(IconPiece, IconPiece)> belong = const {},
    }) => Kin.among(from, to, (2, 2), least: least, belong: belong);

    /// How many of each icon are kin of each other, family by family, and that it is
    /// the same the other way round. Those are left out that are no closer than that
    /// one is a tile and has room for the other, or looked for if [isTile].
    void expectKin(
      List<IconPiece> from,
      List<IconPiece> to,
      List<(int, int)> families, {
      bool isTile = false,
      String? reason,
    }) {
      final there = among(from, to).where((kin) => kin.isClose != isTile);
      final back = among(to, from).where((kin) => kin.isClose != isTile);
      expect(
        there.map((kin) => (kin.goes.length, kin.comes.length)),
        unorderedEquals(families),
        reason: reason,
      );
      expect(
        back.map((kin) => (kin.comes.length, kin.goes.length)),
        unorderedEquals(families),
        reason: 'back: $reason',
      );
    }

    String circle(double r) =>
        'M${12 - r} 12a$r $r 0 1 0 ${2 * r} 0a$r $r 0 1 0 ${-2 * r} 0z';

    test('have edges in common, whichever side of them the ink is on', () {
      // What is left of a disc, and what has been taken out of it.
      expectKin(solids(['${circle(10)}${circle(6)}']), solids([circle(6)]), [
        (1, 1),
      ]);
      // As much ink, but not an edge, is something else.
      expectKin(solids([circle(8)]), solids(['M12 6l6 6l-6 6l-6-6z']), []);
      expectKin(solids(['M2 4h8v16h-8z']), solids(['M14 4h8v16h-8z']), []);
    });

    test('may have mostly the same ink, only bolder', () {
      expectKin(solids([circle(8.5)]), solids([circle(10)]), [(1, 1)]);
      expectKin(solids([circle(6)]), solids([circle(10)]), []);
      // Lines are never far from each other. This is three quarters of a short one.
      expectKin(lines(['M3 12h18']), lines(['M4 12h3v1']), []);
    });

    test('may at least be a tile and what there is room for on it', () {
      const whole = 'M2 2h20v20h-20z';
      final tile = solids(['${whole}M6 7h12v2h-12zM6 15h12v2h-12z']);
      const bar = 'M3 5h18v2h-18z';
      expectKin(solids([bar]), tile, [(1, 1)], isTile: true);
      expectKin(lines(['M4 6h16']), tile, [(1, 1)], isTile: true);
      // For this one there is not, for it sticks out, nor for this one, which is large.
      expectKin(solids(['M12 5h14v2h-14z']), tile, [], isTile: true);
      expectKin(solids(['M4 4h16v13h-16z']), tile, [], isTile: true);
      // And with nothing cut out of it, it is not one.
      expectKin(solids([bar]), solids([whole]), [], isTile: true);
      // Nor is one if there is nothing to come up behind the sign but thin air.
      final frame = solids(['${whole}M4 8h16v8h-16z']);
      expectKin(solids(['M5 11h14v2h-14z']), frame, [], isTile: true);
    });

    test('are not what only fills a hole, or lies on an edge', () {
      final plate = solids(['M2 2h20v20h-20z${circle(1.5)}']);
      expectKin(plate, solids([circle(1.5)]), []);
      expectKin(plate, solids(['M22 10h1.5v4h-1.5z']), []);
    });

    test('are as strong as each other', () {
      final faint = read('fill="red" opacity=".5"', paths([circle(8)]));
      expectKin(solids([circle(8)]), faint, []);
      expectKin(faint, faint, [(1, 1)]);
    });

    test('make no mess of it if they only turn over', () {
      String f(double x) => x.toStringAsFixed(3);
      const r = 0.75, q = r * math.sqrt1_2;
      // A chevron that goes [a] units down and then [b] up, and one that begins with the
      // second leg of that and goes down again as far as the first did.
      (String, String) chevrons(double a, double b) {
        final x = 3 + a, y = 14.0, u = x + b, v = y - b;
        String arc(int way, double x, double y) =>
            'A$r $r 0 0 $way ${f(x)} ${f(y)}';
        return (
          'M${f(3 - q)} ${f(y - a + q)}${arc(1, 3 + q, y - a - q)}'
              'L${f(x)} ${f(y - 2 * q)}L${f(u - q)} ${f(v - q)}'
              '${arc(1, u + q, v + q)}L${f(x + q)} ${f(y + q)}'
              '${arc(1, x - q, y + q)}z',
          'M${f(x - q)} ${f(y - q)}${arc(0, x + q, y + q)}'
              'L${f(u)} ${f(v + 2 * q)}L${f(u + a - q)} ${f(v + a + q)}'
              '${arc(0, u + a + q, v + a - q)}L${f(u + q)} ${f(v - q)}'
              '${arc(0, u - q, v - q)}z',
        );
      }

      for (final (a, b, bar, isMessy) in const [
        // The leg they have in common is little more than half of either.
        (6.0, 7.0, 'M3 10h17v1.7h-17z', false),
        // On the way there should be no more of it than that, and no less.
        (6.0, 7.0, 'M3 9h17v3h-17z', true),
        (6.0, 7.0, 'M8 10h8v1.7h-8z', true),
        // Of these it is most.
        (4.0, 8.0, 'M3 10h17v1.5h-17z', true),
      ]) {
        final (down, up) = chevrons(a, b);
        final kin = among(solids([down]), solids([up])).single;
        expect(
          kin.isMessy(InkMap.of(solids([bar]).single, 2)),
          isMessy,
          reason: '$a, $b by way of $bar',
        );
      }
    });

    test('may stray or lose a little on the way, but no more', () {
      const block = 'M4 4h16v16h-16z', pierced = '${block}M10 10v4h4v-4z';
      const other = 'M4 4h12v12h-12z', apart = 'M5 5h12v12h-12zM11 11v2h2v-2z';
      for (final (one, two, half, isMessy) in const [
        // By a tenth of what they have in common if they are all but the same,
        (block, pierced, 'M4 4h17.2v16h-17.2z', false),
        (block, pierced, 'M4 4h17.8v16h-17.8z', true),
        // and by an eighth if their edges are not where those of the other are.
        (other, apart, 'M5 5h12v12h-12zM8 8v3h3v-3z', false),
        (other, apart, 'M5 5h12v12h-12zM8 8v6h3v-6z', true),
      ]) {
        final kin = among(solids([one]), solids([two])).single;
        expect(
          kin.isMessy(InkMap.of(solids([half]).single, 2)),
          isMessy,
          reason: '$one, $two by way of $half',
        );
      }
    });

    test('are somewhere', () {
      IconPiece nowhere(double x) => pieceOf([
        contourAlong(
          Polybezier.through([
            const Offset(4, 4),
            Offset(x, 4),
            const Offset(20, 20),
          ], isClosed: true),
        ),
      ], solids([circle(8)]).single.ink);
      for (final x in const [double.infinity, double.nan, -double.infinity]) {
        expect(among([nowhere(x)], solids([circle(8)])), isEmpty);
        expect(among(solids([circle(8)]), [nowhere(x)]), isEmpty);
        expect(among([nowhere(x)], [nowhere(x)]), isEmpty);
      }
    });

    test('are a line and what lies on it, or on several', () {
      const bar = 'M3 12h18';
      expectKin(lines([bar]), lines(['M3 12h8', 'M13 12h8']), [(1, 2)]);
      expectKin(lines([bar]), lines(['M3 12h3.5']), [(1, 1)]);
      // Of either of these, no more than half does.
      expectKin(lines([bar]), lines(['M3 12h9v9', 'M21 12h-9v-9']), [(1, 2)]);
      // These have most of it, and it has most of them, but no more. That could be
      // anything, but for lines that are known to belong together.
      final whole = lines([bar]).single;
      final rests = lines(['M3 12h5.5v3.5', 'M21 12h-5.5v-3.5']);
      expectKin([whole], rests, []);
      final [kin] = among(
        [whole],
        rests,
        belong: {(whole, rests[0]), (whole, rests[1])},
      );
      expect(kin.goes, [whole]);
      expect(kin.comes, rests);
    });

    test('are an outline and its solid form, in as many parts as it has', () {
      final outline = lines([circle(9)]);
      // Drawn over the outer edge of the line, or along the middle of it.
      for (final r in const [10.0, 9.0]) {
        expectKin(outline, solids([circle(r)]), [(1, 1)], reason: '$r');
        // In two halves, neither of which is much of it.
        final h = math.sqrt(r * r - 1);
        expectKin(
          outline,
          solids([
            'M11 ${12 - h}a$r $r 0 0 0 0 ${2 * h}z',
            'M13 ${12 - h}a$r $r 0 0 1 0 ${2 * h}z',
          ]),
          [(1, 2)],
          reason: '$r',
        );
      }
    });

    test('are the marks in it as well, whether those are in ink or cut out', () {
      const mark = 'M8 12h8';
      const cut = 'M8 11h8v2h-8z';
      expectKin(lines([circle(9), mark]), solids(['${circle(10)}$cut']), [
        (2, 1),
      ]);
      // As are a line that vanishes in it, and one that sticks out of it.
      expectKin(lines([circle(9), mark]), solids([circle(10)]), [(2, 1)]);
      expectKin(lines([circle(9), 'M14 14l8 8']), solids([circle(10)]), [
        (2, 1),
      ]);
      // Even if much of the edge is that of something else.
      final pierced = solids(['${circle(10)}${circle(3)}']);
      expectKin(lines([circle(9), 'M4 12h2.5']), pierced, [(2, 1)]);
      // What a line covers goes along with it.
      expectKin(
        lines([circle(9), 'M6 12h17.5']),
        solids([circle(10), 'M22.3 11.5h1v1h-1z']),
        [(2, 2)],
      );
      // But not a line that has more to do with the outside, nor another mark.
      expectKin(lines([circle(9), 'M18 18l5 5']), solids([circle(10)]), [
        (1, 1),
      ]);
      expectKin(lines([circle(9), 'M12 8v8']), solids(['${circle(10)}$cut']), [
        (1, 1),
      ]);
    });

    test('fill in what has been drawn along their middle', () {
      for (final r in const [10.0, 9.0]) {
        final [kin] = among(lines([circle(9)]), solids([circle(r)]));
        expect((kin.fillsIn, kin.empties), (true, false), reason: '$r');
        final [back] = among(solids([circle(r)]), lines([circle(9)]));
        expect((back.fillsIn, back.empties), (false, true), reason: '$r');
      }
      final [line] = lines([circle(9)]);
      final [edge] = among([line], solids([circle(9)]));
      expect(edge.isEdge(line), isTrue);
      final [over] = among([line], solids([circle(10)]));
      expect(over.isEdge(line), isFalse);
      expect(edge.isMixed, isTrue);
    });
  });
}
