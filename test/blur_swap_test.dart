import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';
import 'support/stage.dart' show screenOf;

void main() {
  Widget host(String icon) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: IconicBlurSwap(icon, size: 48, color: const Color(0xFF000000)),
    ),
  );

  test(
    'the timing law: outgoing gone by 55%, incoming from 25%, ends crisp',
    () {
      expect(BlurSwapFrame.out(0), (alpha: 1.0, focus: 1.0, scale: 1.0));
      expect(BlurSwapFrame.out(0.55).alpha, 0);
      expect(BlurSwapFrame.out(1).alpha, 0);
      expect(BlurSwapFrame.inn(0.25).alpha, 0);
      expect(BlurSwapFrame.inn(0.25).focus, 0);
      final end = BlurSwapFrame.inn(1);
      expect(end.alpha, 1);
      expect(end.focus, 1);
      expect(end.scale, closeTo(1, 1e-6));
      // The overlap: at 40% both glyphs are on screen, neither crisp.
      final a = BlurSwapFrame.out(0.4);
      final b = BlurSwapFrame.inn(0.4);
      expect(a.alpha, greaterThan(0));
      expect(b.alpha, greaterThan(0));
      expect(a.focus, lessThan(1));
      expect(b.focus, lessThan(1));
    },
  );

  testWidgets('a changed icon plays one swap and settles on the new glyph', (
    tester,
  ) async {
    await IconGeometry.load(MorphIcons.user);
    await IconGeometry.load(MorphIcons.lock);
    await tester.pumpWidget(host(MorphIcons.user));
    await tester.pump();
    expect(find.byType(IconicBlurSwap), findsOneWidget);

    await tester.pumpWidget(host(MorphIcons.lock));
    await tester.pump(IconMotion.iconSwap ~/ 2);
    expect(tester.takeException(), isNull);
    await tester.pump(IconMotion.iconSwap);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduce-motion snaps to the new icon without a clock', (
    tester,
  ) async {
    await IconGeometry.load(MorphIcons.user);
    await IconGeometry.load(MorphIcons.lock);
    Widget reduced(String icon) => MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: host(icon),
    );
    await tester.pumpWidget(reduced(MorphIcons.user));
    await tester.pump();
    await tester.pumpWidget(reduced(MorphIcons.lock));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  // On the web a mask blur under a third of a pixel draws nothing at all, so
  // asking for one makes the icon blink.
  testWidgets('never asks for a blur too slight to be drawn', (tester) async {
    await tester.pumpWidget(host(Icons.menu));
    await tester.pumpWidget(host(Icons.close));
    await tester.pump();
    final swap = tester.widget<CustomPaint>(find.byType(CustomPaint)).painter!;
    final menu = IconGeometry.parse(Icons.menu);
    final close = IconGeometry.parse(Icons.close);
    final ofSwap = _BlurSpy(), ofMorph = _BlurSpy();
    for (var i = 0; i <= 380; i++) {
      swap.paint(ofSwap, const Size.square(24));
      IconicMorphPainter(
        geom: MorphGeometry.build(menu, close, const IconMorphPlan()),
        plan: const IconMorphPlan(),
        color: const Color(0xFF000000),
        progress: AlwaysStoppedAnimation<double>(i / 380),
        motionBlur: true,
      ).paint(ofMorph, const Size.square(24));
      await tester.pump(const Duration(milliseconds: 1));
    }
    // Nor does it leave off any sooner than it has to: that would show as well.
    final screen = PlatformDispatcher.instance.implicitView!;
    final least = closeTo(0.5 / screen.devicePixelRatio, 0.051);
    expect(ofSwap.sigmas.reduce(math.min), least);
    expect(ofMorph.sigmas.reduce(math.min), least);
  });

  testWidgets('gets out of focus and back without a snap', (tester) async {
    // On the screen of a phone, where half a pixel of the layout is a lot.
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    Widget swap(String icon) => RepaintBoundary(key: key, child: host(icon));
    await tester.pumpWidget(swap(Icons.menu));
    await tester.pumpWidget(swap(Icons.heart));
    await tester.pump();
    final changes = <double>[];
    var before = await screenOf(tester, key, pixelRatio: 3);
    for (var ms = 0; ms < 380; ms += 8) {
      await tester.pump(const Duration(milliseconds: 8));
      final now = await screenOf(tester, key, pixelRatio: 3);
      changes.add(now.differenceFrom(before));
      before = now;
    }
    // It changes about as much from one frame to the next as it did before and
    // will after.
    for (var i = 2; i < changes.length - 2; i++) {
      final around =
          (changes[i - 2] + changes[i - 1] + changes[i + 1] + changes[i + 2]) /
          4;
      expect(
        changes[i],
        lessThan(2 * around + 0.05),
        reason: 'at ${8 * i} ms, of $changes',
      );
    }
  });
}

/// Notes the blur of everything drawn on it, at one pixel to the unit and to the
/// one place that a [MaskFilter] tells of.
class _BlurSpy implements Canvas {
  final List<double> sigmas = <double>[];

  @override
  void drawPath(Path path, Paint paint) {
    final sigma = RegExp(r'([\d.]+)\)$').firstMatch('${paint.maskFilter}');
    if (sigma != null) sigmas.add(double.parse(sigma.group(1)!));
  }

  @override
  Object? noSuchMethod(Invocation invocation) => null;
}
