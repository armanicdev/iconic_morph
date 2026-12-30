import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';

IconGeometry svg(String body, {String root = ''}) => IconGeometry.parse(
  '<svg viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
  'stroke-linecap="round" stroke-linejoin="round" $root>$body</svg>',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    IconGeometry.evict();
    IconGeometry.resolver = null;
  });

  group('parsing', () {
    test('a straight line is one contour of the right length', () {
      final c = svg('<path d="M4 12h16"/>').contours.single;
      expect(c.length, closeTo(16, 1e-9));
      expect(c.isClosed, isFalse);
      expect(c.centroid, const Offset(12, 12));
      expect(c.bounds, const Rect.fromLTRB(4, 12, 20, 12));
      expect(c.polygon, same(c.path));
    });

    test('an arc measures what an arc should', () {
      final c = svg('<path d="M4 12A8 8 0 0 1 20 12"/>').contours.single;
      expect(c.length, closeTo(math.pi * 8, 0.01));
      expect(c.pointAt(c.length / 2).dy, closeTo(4, 1e-3));
      expect(c.tangentAt(c.length / 2).dx, closeTo(1, 1e-3));
    });

    test('points are never further apart than asked, and hit every corner', () {
      final g = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill="none" stroke="red" '
        'd="M4 4L20 4L20 20"/></svg>',
        sampleStep: 1.5,
      );
      final c = g.contours.single;
      expect(c.points, contains(const Offset(20, 4)));
      expect(c.points.length, c.cumLength.length);
      expect(c.cumLength.first, 0);
      expect(c.cumLength.last, closeTo(c.length, 1e-9));
      for (var i = 1; i < c.points.length; i++) {
        final step = c.cumLength[i] - c.cumLength[i - 1];
        expect(step, greaterThan(0));
        expect(step, lessThanOrEqualTo(1.5 + 1e-9));
        expect((c.points[i] - c.points[i - 1]).distance, lessThan(1.5 + 1e-9));
      }
    });

    test('any box ends up on the same grid', () {
      for (final (box, scale) in [
        (16.0, 1.5),
        (24.0, 1.0),
        (512.0, 24 / 512),
      ]) {
        final g = IconGeometry.parse(
          '<svg viewBox="0 0 $box $box"><path fill="none" stroke="red" '
          'stroke-width="${box / 12}" d="M0 ${box / 2}H$box"/></svg>',
        );
        expect(g.viewBox, 24);
        expect(g.strokeWidth, closeTo(2, 1e-9), reason: 'box $box × $scale');
        expect(g.contours.single.length, closeTo(24, 1e-9));
        expect(g.contours.single.centroid.dy, closeTo(12, 1e-9));
      }
    });

    test('the pen most of the icon uses is the icon\'s own', () {
      final g = svg(
        '<path d="M1 1h1"/><path d="M1 3h1"/>'
        '<path stroke-width="4" stroke-linecap="butt" d="M1 5h1"/>',
      );
      expect((g.strokeWidth, g.strokeCap), (2, StrokeCap.round));
      final pen = g.pen(black);
      expect((pen.strokeWidth, pen.strokeCap), (2, StrokeCap.round));
      expect(g.pen(black, 3).strokeWidth, 3);
    });

    test('a tick starts with its short leg, whichever way it is stored', () {
      Offset start(String d) =>
          svg('<path d="$d"/>').contours.single.pointAt(0);
      for (final (tick, from) in const [
        ('M20 6 9 17l-5-5', Offset(4, 12)), // Lucide
        ('m9 12 2 2 4-4', Offset(9, 12)),
        ('M22 4 12 14.01 9 11.01', Offset(9, 11.01)), // Feather
        ('M15.3 9.3 11.7 14.3a1 1 0 0 1-1.5.1L8.7 12.6', Offset(8.7, 12.6)),
      ]) {
        expect((start(tick) - from).distance, lessThan(1e-6), reason: tick);
      }
      // Anything else runs the way it was drawn, such as an arrow to its tip.
      for (final (line, from) in const [
        ('M19 12H5', Offset(19, 12)),
        ('m12 19-7-7 7-7', Offset(12, 19)),
        ('M18 9l-6 6-6-6', Offset(18, 9)),
        ('M20 4v7a4 4 0 0 1-4 4H4', Offset(20, 4)),
        ('M18 6 6 18', Offset(18, 6)),
      ]) {
        expect((start(line) - from).distance, lessThan(1e-6), reason: line);
      }
    });

    test('a stroke that names no width is as wide as SVG has it', () {
      IconGeometry icon(String attributes) => IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path d="M4 12h16" $attributes/></svg>',
      );
      expect(icon('stroke="red"').strokeWidth, 1);
      expect(icon('').strokeWidth, 2, reason: 'nothing said at all');
    });

    test('an icon that runs off to infinity is refused', () {
      expect(
        () => svg('<g transform="scale(1e308)"><path d="M9 9h99"/></g>'),
        throwsFormatException,
      );
      for (final d in const [
        'M0 0L1e200 1e200L0 1e200',
        'M1e155 0h9',
        'M0 0A1 1 1e308 0 1 10 10', // an arc turned round out of all reason
        'M1 1A1e155 1e308 9 1 1 5 1e39',
      ]) {
        expect(() => svg('<path d="$d"/>'), throwsFormatException, reason: d);
      }
    });

    testWidgets('a shape that draws nothing has no say in the rest', (
      tester,
    ) async {
      const ring =
          '<path fill="red" fill-rule="evenodd" d="M4 4h16v16H4zM8 8h8v8H8z"/>';
      String icon(String more) => '<svg viewBox="0 0 24 24">$ring$more</svg>';
      final alone = await inkOf(tester, still(IconGeometry.parse(icon(''))));
      for (final empty in const [
        '<path fill="red" d="M12 12"/>',
        '<path stroke="red" fill="none" d="M12 12"/>',
        '<path stroke="red" stroke-width="5" fill="none" d=" "/>',
      ]) {
        final both = IconGeometry.parse(icon(empty));
        expect(both.isFill, isTrue, reason: empty);
        final ink = await inkOf(tester, still(both));
        expect(ink.differenceFrom(alone), 0, reason: empty);
      }
    });

    test('malformed path data is an error that names the place', () {
      expect(() => svg('<path d="M1 1L"/>'), throwsFormatException);
    });
  });

  group('pieces', () {
    test('of an outline are its lines, in order', () {
      final g = IconGeometry.parse(Icons.menu);
      expect(g.pieces, hasLength(3));
      expect(g.pieces.map((p) => p.centroid.dy), [6, 12, 18]);
      expect(g.pieces.every((p) => !p.isFill), isTrue);
    });

    test('a hole belongs to what it is cut from', () {
      final g = IconGeometry.parse(Icons.ring);
      expect(g.isFill, isTrue);
      expect(g.pieces, hasLength(1));
      expect(g.pieces.single.contours, hasLength(2));
      expect(g.pieces.single.outline.length, closeTo(20 * math.pi, 0.05));
    });

    test('separate figures in one path come apart; an island is its own', () {
      const island =
          'M2 2h20v20h-20zM5 5v14h14v-14zM9 9h6v6h-6z' // square, hole, island
          'M30 2h4v4h-4z';
      final g = IconGeometry.parse(
        '<svg viewBox="0 0 36 36"><path fill="red" d="$island"/></svg>',
      );
      expect(g.pieces.map((p) => p.contours.length), [2, 1, 1]);
    });

    testWidgets('of whatever kind add up to the icon', (tester) async {
      final rings = StringBuffer();
      // Rings that touch and cross, one inside the other: the logo of Loop.
      for (final (i, (cx, r))
          in const [
            (12.0, 12.0),
            (12.7, 10.61),
            (12.0, 9.91),
            (12.6, 8.5),
            (12.0, 7.83),
            (12.35, 6.61),
          ].indexed) {
        final sweep = i.isEven ? 0 : 1;
        rings.write(
          'M${cx + r} 12A$r $r 0 1 $sweep ${cx - r} 12A$r $r 0 1 $sweep '
          '${cx + r} 12Z',
        );
      }
      for (final markup in [
        ...Icons.all.values,
        '<svg viewBox="0 0 24 24"><path fill="red" d="$rings"/></svg>',
      ]) {
        final icon = IconGeometry.parse(markup);
        final whole = await inkOf(tester, still(icon));
        final parts = await inkOf(
          tester,
          Drawing((canvas) {
            for (final piece in icon.pieces) {
              piece.paint(canvas, icon.pen(black));
            }
          }),
        );
        expect(parts.differenceFrom(whole), lessThan(0.03), reason: markup);
      }
    });

    test('outlines that cross stay together', () {
      final g = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill="red" '
        'd="M2 2h14v14h-14zM8 8h14v14h-14z"/></svg>',
      );
      expect(g.pieces, hasLength(1));
    });

    test('are told apart quickly, or not at all', () {
      IconGeometry solids(int n) => IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill="red" d="'
        '${'M0 0h24v24H0zM4 4v2h2v-2z' * (n ~/ 2)}"/></svg>',
      );
      expect(solids(20).pieces, hasLength(1));
      final clock = Stopwatch()..start();
      expect(solids(10000).pieces, hasLength(1));
      expect(clock.elapsedMilliseconds, lessThan(2000));
    });

    test('the outline is what goes round the rest, not what is longest', () {
      // A comb inside a square: much the longer line of the two.
      final comb =
          <String>[
            for (var i = 0; i < 8; i++)
              'V${i.isEven ? 19 : 5}H${6.0 + 1.5 * i}',
          ].join();
      final icon = IconGeometry.parse(
        '<svg viewBox="0 0 24 24"><path fill-rule="evenodd" '
        'd="M2 2h20v20H2ZM5 5$comb V20H5Z"/></svg>',
      );
      final piece = icon.pieces.single;
      expect(piece.contours[1].length, greaterThan(piece.outline.length));
      expect(piece.outline, same(piece.contours[0]));
    });

    test('are ranked from the top down, ties in drawing order', () {
      final g = svg('<path d="M4 18h8M4 6h8M14 6h6M4 12h16"/>');
      expect(g.piecesTopDown.map((p) => p.bounds.left), [4, 14, 4, 4]);
      expect(g.piecesTopDown.map((p) => p.centroid.dy), [6, 6, 12, 18]);
    });
  });

  group('painting', () {
    testWidgets('a line of no width is not there', (tester) async {
      final heart = IconGeometry.parse(Icons.heart);
      for (final width in const [0.0, 0.0009]) {
        final ink = await inkOf(tester, still(heart, strokeWidth: width));
        expect(ink.amount, 0, reason: '$width');
      }
      final hair = await inkOf(tester, still(heart, strokeWidth: 0.01));
      expect(hair.amount, inExclusiveRange(0, 10));
    });

    testWidgets('strokes strokes, fills fills, and leaves holes open', (
      tester,
    ) async {
      final menu = await inkOf(tester, still(IconGeometry.parse(Icons.menu)));
      // Three bars 16 long and 2 wide with round ends, at 4 px to the unit.
      expect(menu.amount, closeTo(3 * (16 * 2 + math.pi) * 16, 12));
      final ring = await inkOf(tester, still(IconGeometry.parse(Icons.ring)));
      expect(ring.amount, closeTo(math.pi * (100 - 25) * 16, 20));
      expect(ring.at(48, 48), 0);
    });

    testWidgets('duotone keeps its light half light', (tester) async {
      final ink = await inkOf(tester, still(IconGeometry.parse(Icons.duotone)));
      expect(ink.at(48, 48), closeTo(0.25, 0.02));
      expect(ink.at(48, 24), 1);
    });

    testWidgets('a weight of your own scales every line in proportion', (
      tester,
    ) async {
      final g = svg(
        '<path d="M4 6h16"/><path d="M4 11h16"/>'
        '<path stroke-width="4" d="M4 17h16"/>',
      );
      final ink = await inkOf(tester, still(g, strokeWidth: 1));
      double thickness(int y0, int y1) {
        var sum = 0.0;
        for (var y = y0; y < y1; y++) {
          sum += ink.at(48, y);
        }
        return sum / 4;
      }

      expect(thickness(16, 34), closeTo(1, 0.05));
      expect(thickness(56, 80), closeTo(2, 0.05));
    });

    testWidgets('hands the pen back as it was', (tester) async {
      for (final icon in Icons.all.values) {
        final g = IconGeometry.parse(icon);
        final pen = g.pen(const Color(0x80112233));
        final before = '$pen';
        await inkOf(
          tester,
          Drawing((canvas) => g.paint(canvas, pen, alpha: 0.5)),
        );
        for (final piece in g.pieces) {
          await inkOf(
            tester,
            Drawing(
              (canvas) => piece.paintRange(canvas, pen, 0, 0.6, alpha: 0.4),
            ),
          );
        }
        expect('$pen', before);
      }
    });

    testWidgets('a piece drawn in full is the piece at rest', (tester) async {
      for (final MapEntry(:key, :value) in Icons.all.entries) {
        final g = IconGeometry.parse(value);
        final pen = g.pen(black);
        final drawn = await inkOf(
          tester,
          Drawing((c) {
            for (final p in g.pieces) {
              p.paintRange(c..save(), pen, 0, 1);
              c.restore();
            }
          }),
        );
        final rest = await inkOf(
          tester,
          Drawing((c) {
            for (final p in g.pieces) {
              p.paint(c, pen);
            }
          }),
        );
        expect(drawn.differenceFrom(rest), 0, reason: key);
      }
    });
  });

  group('geometry of your own', () {
    const corners = [
      Offset(4, 4),
      Offset(20, 4),
      Offset(20, 20),
      Offset(4, 20),
    ];

    IconGeometry square({required bool isFill}) {
      final around = [...corners, corners.first];
      final line = IconContour(around, [
        for (var i = 0; i < around.length; i++) 16.0 * i,
      ], true);
      return IconGeometry(
        path: Path()..addPolygon(corners, true),
        contours: [line],
        viewBox: 24,
        isFill: isFill,
      );
    }

    testWidgets('draws, plays and morphs like that of any icon', (
      tester,
    ) async {
      for (final isFill in [false, true]) {
        final own = square(isFill: isFill);
        final paint =
            isFill
                ? 'fill="red"'
                : 'fill="none" stroke="red" stroke-width="2" '
                    'stroke-linecap="round" stroke-linejoin="round"';
        final read = IconGeometry.parse(
          '<svg viewBox="0 0 24 24"><path d="M4 4h16v16H4Z" $paint/></svg>',
        );
        expect(own.pieces.single.isFill, isFill);
        expect(own.totalLength, 64);
        expect('$own', '$read');
        for (final (a, b) in <(CustomPainter, CustomPainter)>[
          (still(own), still(read)),
          for (final effect in const <IconEffect>[
            IconSpin3D(),
            IconTrimDraw(),
            IconTrace(),
          ])
            (effectAt(effect, own, 0.4), effectAt(effect, read, 0.4)),
        ]) {
          final mine = await inkOf(tester, a), theirs = await inkOf(tester, b);
          expect(mine.differenceFrom(theirs), lessThan(0.005));
        }
        final heart = IconGeometry.parse(Icons.heart);
        for (final (from, to) in [(own, heart), (heart, own)]) {
          const plan = IconMorphPlan();
          final ends = await inkOf(
            tester,
            IconicMorphPainter(
              geom: MorphGeometry.build(from, to, plan),
              plan: plan,
              color: black,
              progress: const AlwaysStoppedAnimation<double>(1),
            ),
          );
          expect(ends.differenceFrom(await inkOf(tester, still(to))), 0);
        }
      }
    });

    testWidgets('may be on a box of any size', (tester) async {
      IconGeometry cross(double box) {
        final k = box / 24;
        IconContour line(Offset a, Offset b) =>
            IconContour([a * k, b * k], [0, (b - a).distance * k], false);
        final lines = [
          line(const Offset(6, 6), const Offset(18, 18)),
          line(const Offset(18, 6), const Offset(6, 18)),
        ];
        final path = Path();
        for (final line in lines) {
          path.addPath(line.path, Offset.zero);
        }
        return IconGeometry(
          path: path,
          contours: lines,
          viewBox: box,
          isFill: false,
          strokeWidth: 2 * k,
        );
      }

      final menu = IconGeometry.parse(Icons.menu);
      final right = await inkOf(tester, still(cross(24)));
      for (final box in const [1.0, 24.0, 100.0]) {
        final own = cross(box);
        expect(own.viewBox, 24);
        expect(own.strokeWidth, closeTo(2, 1e-9));
        expect(own.contours.first.length, closeTo(12 * math.sqrt2, 1e-6));
        expect(own.contours.first.points.last.dx, closeTo(18, 1e-9));
        expect(own.contours.first.cumLength.last, own.contours.first.length);
        final ink = await inkOf(tester, still(own));
        expect(ink.differenceFrom(right), lessThan(1e-3));
        // Whichever it becomes, or was.
        const plan = IconMorphPlan();
        for (final (a, b, t) in [(menu, own, 0.0), (own, menu, 1.0)]) {
          final now = await inkOf(
            tester,
            IconicMorphPainter(
              geom: MorphGeometry.build(a, b, plan),
              plan: plan,
              color: black,
              progress: AlwaysStoppedAnimation<double>(t),
            ),
          );
          expect(now.differenceFrom(await inkOf(tester, still(menu))), 0);
        }
      }
    });
  });

  group('loading', () {
    /// Serves [files] in place of the asset bundle and counts the reads.
    Map<String, int> serve(Map<String, String> files) {
      final reads = <String, int>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('flutter/assets', (message) async {
            final name = utf8.decode(message!.buffer.asUint8List());
            reads[name] = (reads[name] ?? 0) + 1;
            final file = files[name];
            return file == null
                ? null
                : ByteData.sublistView(utf8.encode(file));
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMessageHandler('flutter/assets', null);
        rootBundle.clear();
      });
      return reads;
    }

    test('markup is ready at once', () {
      expect(IconGeometry.peek(Icons.menu), isNotNull);
      expect(
        identical(IconGeometry.peek(Icons.menu), IconGeometry.peek(Icons.menu)),
        isTrue,
      );
    });

    test('markup made up as an app goes does not pile up', () {
      String gauge(int value) =>
          '<svg><path stroke="red" d="M0 9h$value"/></svg>';
      final first = IconGeometry.peek(gauge(1));
      final kept = IconGeometry.peek(Icons.menu);
      for (var i = 2; i < 400; i++) {
        IconGeometry.peek(gauge(i));
        // Whatever is still being asked for stays.
        expect(IconGeometry.peek(Icons.menu), same(kept));
      }
      expect(IconGeometry.peek(gauge(1)), isNot(same(first)));
    });

    test('an asset is ready once it has loaded', () async {
      serve({'a.svg': Icons.menu});
      expect(IconGeometry.peek('a.svg'), isNull);
      final g = await IconGeometry.load('a.svg');
      expect(identical(IconGeometry.peek('a.svg'), g), isTrue);
    });

    test('asking many times at once reads it one time', () async {
      final asked = <String>[];
      IconGeometry.resolver = (icon) async {
        asked.add(icon);
        await Future<void>.delayed(Duration.zero);
        return (viewBox: 24.0, isFill: false, pathData: ['M4 12h16']);
      };
      final all = await Future.wait([
        for (var i = 0; i < 20; i++) IconGeometry.load('x'),
      ]);
      expect(asked, ['x']);
      expect(all.toSet(), hasLength(1));
    });

    test('a failure is passed on and not remembered', () async {
      final files = <String, String>{};
      serve(files);
      await expectLater(IconGeometry.load('late.svg'), throwsFlutterError);
      files['late.svg'] = Icons.menu;
      expect((await IconGeometry.load('late.svg')).pieces, hasLength(3));
    });

    test('getting icons ready reports a broken one, and goes on', () async {
      serve({'a.svg': Icons.menu, 'odd.svg': '<svg><path d="M1 1Lx"/></svg>'});
      final reported = <FlutterErrorDetails>[];
      final report = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = report);
      await IconGeometry.precache([
        'none.svg',
        'odd.svg',
        '<svg><path',
        'a.svg',
      ]);
      FlutterError.onError = report;
      expect(IconGeometry.peek('a.svg'), isNotNull);
      expect(reported.map((e) => '${e.context}'), [
        contains('"none.svg"'),
        contains('"odd.svg"'),
      ]);
    });

    test('icons can come from a bundle of your own, a manifest too', () async {
      addTearDown(() => IconGeometry.bundle = rootBundle);
      IconGeometry.bundle = _Shelf({
        'menu': Icons.menu,
        'all.json': '{"line":{"vb":24,"fill":false,"d":["M4 12h16"]}}',
      });
      expect((await IconGeometry.load('menu')).pieces, hasLength(3));
      IconGeometry.useManifest('all.json');
      expect((await IconGeometry.load('line')).pieces, hasLength(1));
      await expectLater(IconGeometry.load('none'), throwsA(isA<StateError>()));
    });

    test('markup that cannot be read fails the load, and does not throw', () {
      final load = IconGeometry.load('<svg><path fill="red" d="M1 1L"/></svg>');
      expect(load, throwsFormatException);
    });

    test('evicting mid-load keeps the old answer out of the cache', () async {
      final gate = Completer<void>();
      IconGeometry.resolver = (icon) async {
        await gate.future;
        return (viewBox: 24.0, isFill: false, pathData: ['M4 12h16']);
      };
      final pending = IconGeometry.load('x');
      IconGeometry.evict();
      gate.complete();
      await pending;
      expect(IconGeometry.peek('x'), isNull);
    });

    test('precache readies everything it is given', () async {
      serve({'a.svg': Icons.menu, 'b.svg': Icons.close});
      await IconGeometry.precache(['a.svg', 'b.svg', Icons.heart]);
      expect(IconGeometry.peek('a.svg'), isNotNull);
      expect(IconGeometry.peek('b.svg'), isNotNull);
    });

    test('a different sample step is a different geometry', () async {
      serve({'a.svg': Icons.menu});
      final fine = await IconGeometry.load('a.svg', sampleStep: 0.1);
      expect(IconGeometry.peek('a.svg'), isNull);
      expect(IconGeometry.peek('a.svg', sampleStep: 0.1), same(fine));
    });

    group('from a manifest', () {
      test('reads it once, and falls back to the SVG', () async {
        final reads = serve({
          'icons.json': json.encode({
            'a.svg': {
              'vb': 24,
              'fill': false,
              'd': ['M4 12h16'],
            },
          }),
          'b.svg': Icons.close,
        });
        IconGeometry.useManifest('icons.json');
        final loaded = await Future.wait([
          IconGeometry.load('a.svg'),
          IconGeometry.load('b.svg'),
        ]);
        expect(loaded[0].pieces, hasLength(1));
        expect(loaded[1].pieces, hasLength(2));
        expect(reads, {'icons.json': 1, 'b.svg': 1});
      });

      test(
        'setting a resolver takes its place, and the other way round',
        () async {
          serve({
            'icons.json':
                '{"x":{"vb":24,"fill":false,"d":["M1 1h1","M2 2h1"]}}',
          });
          IconGeometry.useManifest('icons.json');
          IconGeometry.resolver =
              (_) async => (
                viewBox: 24.0,
                isFill: false,
                pathData: ['M4 12h16'],
              );
          expect((await IconGeometry.load('x')).pieces, hasLength(1));
          IconGeometry.evict();
          IconGeometry.useManifest('icons.json');
          expect(IconGeometry.resolver, isNull);
          expect((await IconGeometry.load('x')).pieces, hasLength(2));
        },
      );

      test('an entry that is not one names itself', () async {
        serve({'icons.json': '{"x":"y.svg"}'});
        IconGeometry.useManifest('icons.json');
        await expectLater(
          IconGeometry.load('x'),
          throwsA(
            isFormatException.having(
              (e) => e.message,
              'message',
              contains('"x"'),
            ),
          ),
        );
      });

      test('one that did not load is tried again', () async {
        serve({});
        IconGeometry.useManifest('icons.json');
        await expectLater(IconGeometry.load('x'), throwsA(anything));
        serve({'icons.json': '{"x":{"vb":24,"fill":false,"d":["M1 1h1"]}}'});
        expect((await IconGeometry.load('x')).pieces, hasLength(1));
      });

      test('something that is not a manifest says so', () async {
        serve({'icons.json': '[1,2]'});
        IconGeometry.useManifest('icons.json');
        await expectLater(IconGeometry.load('x'), throwsFormatException);
      });
    });
  });
}

/// A bundle that has [files] and nothing else.
class _Shelf extends CachingAssetBundle {
  _Shelf(this.files);
  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final file = files[key];
    if (file == null) throw StateError('no $key on the shelf');
    return ByteData.sublistView(utf8.encode(file));
  }
}
