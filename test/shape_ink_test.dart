import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/src/morph/shape_ink.dart';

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
}
