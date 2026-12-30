import 'dart:math' as math;
import 'dart:ui' show PictureRecorder;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'effects_test.dart' show effects;
import 'support/render.dart';

/// Icons that were not read from an SVG, which would have been refused.
void main() {
  final random = math.Random(5);
  double some() => switch (random.nextInt(8)) {
    0 => double.nan,
    1 => double.infinity,
    2 => -1e300,
    3 => 1e12,
    _ => 24 * random.nextDouble(),
  };

  IconContour line() {
    final points = <Offset>[
      for (var i = random.nextInt(5); i >= -1; i--) Offset(some(), some()),
    ];
    if (random.nextBool()) points.add(points.first);
    var length = 0.0;
    return IconContour(points, <double>[
      0,
      for (var i = 1; i < points.length; i++)
        length += (points[i] - points[i - 1]).distance,
    ], points.first == points.last);
  }

  IconGeometry icon() => IconGeometry(
    path: Path(),
    contours: <IconContour>[
      for (var i = random.nextInt(3); i >= 0; i--) line(),
    ],
    viewBox: 24,
    isFill: random.nextBool(),
  );

  void draw(CustomPainter painter) {
    final recorder = PictureRecorder();
    painter.paint(Canvas(recorder), const Size.square(24));
    recorder.endRecording().dispose();
  }

  test('may hold anything, and become each other all the same', () {
    const spec = ShapeMorphSpec();
    const plan = IconMorphPlan();
    for (var i = 0; i < 1000; i++) {
      final a = icon(), b = icon();
      final at = AlwaysStoppedAnimation<double>(random.nextDouble());
      draw(
        ShapeMorphPainter(
          geometry: ShapeMorphGeometry.build(a, b, spec),
          animation: at,
          color: black,
        ),
      );
      draw(
        IconicMorphPainter(
          geom: MorphGeometry.build(a, b, plan),
          plan: plan,
          progress: at,
          color: black,
        ),
      );
    }
  });

  test('may hold anything, whatever is done with it', () {
    // As small as if it had been drawn on a grid the size of the solar system.
    final speck = IconGeometry.parse(
      '<svg viewBox="0 0 1e150 24"><path d="M4 4h16v16z"/></svg>',
    );
    for (final MapEntry(key: name, value: effect) in effects.entries) {
      for (final (i, geom)
          in [speck, for (var i = 0; i < 200; i++) icon()].indexed) {
        final t = AlwaysStoppedAnimation<double>(random.nextDouble());
        expect(
          () => draw(
            IconEffectPainter(
              geom: geom,
              effect: effect,
              progress: t,
              color: black,
            ),
          ),
          returnsNormally,
          reason: '$name of $i at ${t.value}',
        );
      }
    }
  });
}
