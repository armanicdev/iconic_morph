import 'dart:ui' show PictureRecorder;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph/src/ink.dart' as ink;

import 'support/render.dart';

const _red = Color(0xFFFF0000);
const _blue = Color(0xFF0000FF);

/// Two strokes that cross.
final Path _across =
    Path()..addPolygon(const [Offset(2, 12), Offset(22, 12)], false);
final Path _down =
    Path()..addPolygon(const [Offset(12, 2), Offset(12, 22)], false);

Paint _pen([Color color = black]) =>
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

class _Draw extends CustomPainter {
  _Draw(this.draw);
  final void Function(Canvas canvas) draw;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    draw(canvas);
  }

  @override
  bool shouldRepaint(_Draw old) => true;
}

/// Matches a painter that takes [n] draws.
Matcher _takes(int n) => paintsExactlyCountTimes(#drawPath, n);

void Function(Canvas) _painted(CustomPainter painter) =>
    (canvas) => painter.paint(canvas, const Size.square(48));

void main() {
  group('drawn together', () {
    void line(
      Canvas canvas,
      Paint pen,
      Path path, {
      double alpha = 1,
      double? width,
      StrokeCap? cap,
      StrokeJoin? join,
    }) => ink.drawInk(
      canvas,
      path,
      pen,
      style: PaintingStyle.stroke,
      alpha: alpha,
      width: width,
      cap: cap,
      join: join,
    );

    test('lines of one ink take one draw, whichever way they come', () {
      void both(Canvas canvas) {
        final pen = _pen();
        ink.drawTogether(canvas, pen, () {
          line(canvas, pen, _across);
          line(canvas, pen, _down, width: 2, cap: StrokeCap.round);
          ink.drawLine(canvas, pen, (path) => path.addPath(_down, Offset.zero));
        });
      }

      expect(both, _takes(1));
    });

    testWidgets('they meet as they do in a single path', (tester) async {
      // Small enough for every edge to be a soft one.
      final apart = await inkOf(
        tester,
        _Draw((canvas) {
          line(canvas, _pen(), _across);
          line(canvas, _pen(), _across);
        }),
        px: 17,
      );
      final whole = await inkOf(
        tester,
        _Draw((canvas) => line(canvas, _pen(), _across)),
        px: 17,
      );
      final together = await inkOf(
        tester,
        _Draw((canvas) {
          final pen = _pen();
          ink.drawTogether(canvas, pen, () {
            line(canvas, pen, _across);
            line(canvas, pen, _across);
          });
        }),
        px: 17,
      );
      expect(apart.differenceFrom(whole), greaterThan(0.05));
      expect(together.differenceFrom(whole), lessThan(0.005));
    });

    test('a line of another ink does not join them', () {
      for (final other in <void Function(Canvas, Paint)>[
        (canvas, pen) => line(canvas, pen, _down, width: 3),
        (canvas, pen) => line(canvas, pen, _down, cap: StrokeCap.square),
        (canvas, pen) => line(canvas, pen, _down, join: StrokeJoin.bevel),
        (canvas, pen) => line(canvas, pen, _down, alpha: 0.5),
        (canvas, pen) =>
            ink.drawInk(canvas, _down, pen, style: PaintingStyle.fill),
        (canvas, pen) {
          pen.maskFilter = const MaskFilter.blur(BlurStyle.normal, 1);
          line(canvas, pen, _down);
          pen.maskFilter = null;
        },
      ]) {
        final pen = _pen();
        expect(
          (Canvas canvas) => ink.drawTogether(canvas, pen, () {
            line(canvas, pen, _across);
            other(canvas, pen);
          }),
          _takes(2),
        );
        expect((pen.strokeWidth, pen.strokeCap), (2, StrokeCap.round));
        expect((pen.style, pen.color), (PaintingStyle.stroke, black));
      }
    });

    testWidgets('another colour goes on top of what came before it', (
      tester,
    ) async {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      final pen = _pen(_red);
      ink.drawTogether(canvas, pen, () {
        line(canvas, pen, _across);
        ink.dip(canvas, pen, _blue);
        line(canvas, pen, _down);
      });
      final picture = recorder.endRecording();
      final pixels = await tester.runAsync(() async {
        final image = await picture.toImage(24, 24);
        return (await image.toByteData())!;
      });
      picture.dispose();
      Color at(int x, int y) {
        final rgba = pixels!.getUint32(4 * (24 * y + x));
        return Color(rgba >> 8 | (rgba & 0xFF) << 24);
      }

      expect(at(4, 12), _red);
      expect(at(12, 4), _blue);
      expect(at(12, 12), _blue);
      expect(pen.color, _blue);
    });

    test('a draw that fails leaves nothing behind for the next', () {
      final pen = _pen();
      expect((Canvas canvas) {
        expect(
          () => ink.drawTogether(canvas, pen, () {
            line(canvas, pen, _across);
            throw StateError('halfway');
          }),
          throwsStateError,
        );
        line(canvas, pen, _down);
        ink.drawTogether(canvas, pen, () {});
      }, _takes(1));
    });
  });

  group('a morph', () {
    final bell = IconGeometry.parse(
      '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
      'stroke-linecap="round" stroke-linejoin="round"><path d="M6 8a6 6 0 0 1 12 '
      '0c0 7 3 9 3 9H3s3-2 3-9M10.3 21a1.94 1.94 0 0 0 3.4 0"/></svg>',
    );
    final menu = IconGeometry.parse(Icons.menu);
    final close = IconGeometry.parse(Icons.close);

    test('puts every line that is not fading down at once', () {
      // Nothing has begun to fade yet, and all of it is one ink.
      const clock = AlwaysStoppedAnimation<double>(1e-9);
      const slate = Color(0xFF112233);
      for (final (a, b) in [(menu, bell), (bell, menu), (menu, close)]) {
        const plan = IconMorphPlan(exitFade: 1);
        for (final painter in <CustomPainter>[
          ShapeMorphPainter(
            geometry: ShapeMorphGeometry.build(a, b, const ShapeMorphSpec()),
            animation: clock,
            color: slate,
          ),
          IconicMorphPainter(
            geom: MorphGeometry.build(a, b, plan),
            plan: plan,
            progress: clock,
            color: slate,
          ),
        ]) {
          expect(_painted(painter), _takes(1));
        }
      }
    });

    testWidgets('sets off with its lines meeting as they do in the icon', (
      tester,
    ) async {
      // A film strip, whose frames share their edges.
      final film = IconGeometry.parse(
        '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="1.5" '
        'stroke-linecap="round" stroke-linejoin="round"><path d="M3 5h18M3 5v14'
        'M21 5v14M3 19h18M7.5 5v14M16.5 5v14M3 5h4.5M3 12h4.5M16.5 12H21M7.5 12h9'
        'M3 19h4.5M7.5 5h9"/></svg>',
      );
      final rest = await inkOf(tester, still(film), px: 48);
      for (final painter in <CustomPainter>[
        ShapeMorphPainter(
          geometry: ShapeMorphGeometry.build(
            film,
            bell,
            const ShapeMorphSpec(),
          ),
          animation: const AlwaysStoppedAnimation<double>(1e-6),
          color: black,
        ),
        IconicMorphPainter(
          geom: MorphGeometry.build(film, bell, const IconMorphPlan()),
          plan: const IconMorphPlan(),
          progress: const AlwaysStoppedAnimation<double>(1e-6),
          color: black,
        ),
      ]) {
        final first = await inkOf(tester, painter, px: 48);
        expect(first.differenceFrom(rest), lessThan(0.01));
      }
    });
  });
}
