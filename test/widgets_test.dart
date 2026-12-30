import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';

const Duration ms100 = Duration(milliseconds: 100);
const Duration ms200 = Duration(milliseconds: 200);

/// Puts [child] on screen, optionally with reduced motion asked for.
Widget host(Widget child, {bool reduced = false}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduced),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: child),
  ),
);

/// The painter showing right now.
T painter<T extends CustomPainter>(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byType(CustomPaint)).painter! as T;

double progress(WidgetTester tester) => switch (painter<CustomPainter>(
  tester,
)) {
  final IconEffectPainter p => p.progress.value,
  final IconicMorphPainter p => p.progress.value,
  final ShapeMorphPainter p => p.animation.value,
  final other => throw StateError('$other has no progress'),
};

/// Something a designer might hand over by mistake.
const String _nothing = '<svg viewBox="0 0 24 24"><text>A</text></svg>';

/// [icon] standing still.
CustomPainter _stillPainter(String icon) => still(IconGeometry.parse(icon));

/// An effect that does nothing but take its time.
class Still extends IconEffect with IconEffectEquality {
  const Still({this.duration = ms200, this.loops = false, this.id = 0});

  @override
  final Duration duration;
  @override
  final bool loops;
  final int id;
  @override
  double get restValue => 0.5;
  @override
  List<Object?> get props => [duration, loops, id];
  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) => geom.paint(canvas, paint);
}

/// Holds every icon named `slow…` back until told to let go of it.
class Gate {
  final Map<String, Completer<void>> _waiting = {};

  Gate() {
    IconGeometry.resolver = (icon) async {
      if (!icon.startsWith('slow')) return null;
      await (_waiting[icon] ??= Completer<void>()).future;
      if (icon.endsWith('broken')) throw StateError('no such icon');
      return (viewBox: 24.0, isFill: false, pathData: ['M4 12h16']);
    };
  }

  void open(String icon) => (_waiting[icon] ??= Completer<void>()).complete();
}

void main() {
  tearDown(() {
    IconGeometry.evict();
    IconGeometry.resolver = null;
    IconAnimations.reset();
  });

  group('IconImage', () {
    testWidgets('markup is there on the first frame', (tester) async {
      await tester.pumpWidget(host(const IconImage.svg(Icons.menu)));
      expect(painter<CustomPainter>(tester), isNotNull);
      expect(tester.getSize(find.byType(IconImage)), const Size.square(24));
    });

    testWidgets('keeps the old icon up until the new one is ready', (
      tester,
    ) async {
      final gate = Gate();
      await tester.pumpWidget(host(const IconImage.asset(Icons.menu)));
      final before = painter<CustomPainter>(tester);
      await tester.pumpWidget(host(const IconImage.asset('slow')));
      expect(painter<CustomPainter>(tester).shouldRepaint(before), isFalse);
      gate.open('slow');
      await tester.pump();
      await tester.pump();
      expect(painter<CustomPainter>(tester).shouldRepaint(before), isTrue);
    });

    testWidgets('is an image to a screen reader when it has a name', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        host(const IconImage.svg(Icons.menu, semanticLabel: 'Menu')),
      );
      expect(
        tester.getSemantics(find.byType(IconImage)),
        matchesSemantics(label: 'Menu', isImage: true),
      );
      semantics.dispose();
    });

    testWidgets('is centred when given room of another shape', (tester) async {
      await tester.pumpWidget(
        host(
          const SizedBox(
            width: 200,
            height: 100,
            child: IconImage.svg(Icons.menu),
          ),
        ),
      );
      final ink = await inkOf(
        tester,
        painter<CustomPainter>(tester),
        size: const Size(200, 100),
      );
      expect(ink.bounds.center.dx, closeTo(100, 1));
      expect(ink.bounds.center.dy, closeTo(50, 1));
    });

    testWidgets('an icon that cannot be loaded is reported, not thrown', (
      tester,
    ) async {
      final gate = Gate();
      await tester.pumpWidget(host(const IconImage.asset('slow broken')));
      gate.open('slow broken');
      await tester.pump();
      expect(tester.takeException(), isStateError);
      expect(find.byType(IconImage), findsOneWidget);
      // So is markup that cannot be read, even though that is found out at once.
      await tester.pumpWidget(
        host(const IconImage.svg('<svg><path fill="red" d="M1 1L"/></svg>')),
      );
      expect(tester.takeException(), isFormatException);
    });
  });

  group('IconicAnimatedIcon', () {
    testWidgets('an effect that is new waits, where the one before it did', (
      tester,
    ) async {
      Widget build(IconEffect effect) =>
          host(IconicAnimatedIcon(Icons.menu, effect: effect, autoplay: false));
      await tester.pumpWidget(build(const Still()));
      expect(progress(tester), 0.5);
      await tester.pumpWidget(build(const IconSpin3D()));
      expect(progress(tester), 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('plays once ready, says when it is done, and stays there', (
      tester,
    ) async {
      var ends = 0;
      await tester.pumpWidget(
        host(
          IconicAnimatedIcon(
            Icons.menu,
            effect: const Still(),
            onEnd: () => ends++,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(ms100);
      expect(progress(tester), closeTo(0.5, 1e-9));
      expect(ends, 0);
      await tester.pumpAndSettle();
      expect(progress(tester), 1);
      expect(ends, 1);
    });

    testWidgets('waits for its controller when told not to play by itself', (
      tester,
    ) async {
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      var ends = 0;
      await tester.pumpWidget(
        host(
          IconicAnimatedIcon(
            Icons.menu,
            effect: const Still(),
            controller: remote,
            autoplay: false,
            onEnd: () => ends++,
          ),
        ),
      );
      expect(progress(tester), 0.5); // at rest
      expect(tester.binding.hasScheduledFrame, isFalse);

      remote.play();
      await tester.pump();
      await tester.pump(ms100);
      remote.stop();
      expect(progress(tester), 0.5);
      await tester.pumpAndSettle();
      expect(ends, 0, reason: 'a stopped play did not end');

      remote.play();
      await tester.pumpAndSettle();
      expect(ends, 1);
    });

    testWidgets('a play that comes before the icon does is not lost', (
      tester,
    ) async {
      final gate = Gate();
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      await tester.pumpWidget(
        host(
          IconicAnimatedIcon(
            'slow',
            effect: const Still(),
            controller: remote,
            autoplay: false,
          ),
        ),
      );
      remote.play();
      gate.open('slow');
      await tester.pump();
      await tester.pump();
      await tester.pump(ms100);
      expect(progress(tester), closeTo(0.5, 0.01));
      await tester.pumpAndSettle();
      expect(progress(tester), 1);
    });

    testWidgets('a rebuild with an equal effect does not start it over', (
      tester,
    ) async {
      // Built afresh each time, as a parent that is not const would.
      Widget build(int id) =>
          host(IconicAnimatedIcon(Icons.menu, effect: Still(id: id)));
      await tester.pumpWidget(build(1));
      await tester.pump();
      await tester.pump(ms100);
      await tester.pumpWidget(build(1));
      expect(progress(tester), closeTo(0.5, 1e-9));
      await tester.pumpWidget(build(2));
      expect(progress(tester), 0);
      await tester.pumpAndSettle();
    });

    testWidgets('time can be stretched', (tester) async {
      await tester.pumpWidget(
        host(
          const IconicAnimatedIcon(Icons.menu, effect: Still(), timeScale: 4),
        ),
      );
      await tester.pump();
      await tester.pump(ms200);
      expect(progress(tester), closeTo(0.25, 1e-9));
      await tester.pumpAndSettle();
    });

    testWidgets('under reduced motion shows where a play ends, for as long', (
      tester,
    ) async {
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      var ends = 0;
      await tester.pumpWidget(
        host(
          IconicAnimatedIcon(
            Icons.menu,
            effect: const Still(),
            controller: remote,
            onEnd: () => ends++,
          ),
          reduced: true,
        ),
      );
      expect(progress(tester), 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(ms100);
      expect(ends, 0);
      await tester.pump(ms100);
      expect(ends, 1);
      remote.play();
      await tester.pump(ms100);
      remote.stop();
      expect(progress(tester), 0.5, reason: 'the frame it rests on');
      await tester.pump(ms200);
      expect(ends, 1, reason: 'a stopped play did not end');
    });

    testWidgets('follows reduced motion as it is turned on and off', (
      tester,
    ) async {
      const icon = IconicAnimatedIcon(Icons.menu, effect: Still(loops: true));
      await tester.pumpWidget(host(icon));
      await tester.pump(ms100);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(host(icon, reduced: true));
      await tester.pump();
      expect(progress(tester), 0.5);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(host(icon));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
    });

    testWidgets('a loop takes up a new speed from where it is', (tester) async {
      Widget build(double timeScale) => host(
        IconicAnimatedIcon(
          Icons.menu,
          effect: const Still(loops: true),
          timeScale: timeScale,
        ),
      );
      await tester.pumpWidget(build(1));
      await tester.pump();
      await tester.pump(ms100);
      expect(progress(tester), closeTo(0.5, 1e-9));
      await tester.pumpWidget(build(4));
      expect(progress(tester), closeTo(0.5, 1e-9));
      await tester.pump();
      await tester.pump(ms100);
      expect(progress(tester), closeTo(0.625, 1e-9));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a new effect rests too while motion is reduced', (
      tester,
    ) async {
      Widget build(IconEffect effect) =>
          host(IconicAnimatedIcon(Icons.menu, effect: effect), reduced: true);
      await tester.pumpWidget(build(const Still()));
      await tester.pumpWidget(build(const IconTrimDraw()));
      expect(progress(tester), 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('an effect that comes with a new icon waits for it', (
      tester,
    ) async {
      final gate = Gate();
      var ends = 0;
      Widget build(String icon, IconEffect effect) =>
          host(IconicAnimatedIcon(icon, effect: effect, onEnd: () => ends++));
      await tester.pumpWidget(build(Icons.menu, const Still()));
      await tester.pump();
      await tester.pump(ms100);
      // Done: a tick that draws itself on. Until it is there, the old icon goes
      // on with what it was doing, and does not turn into half a tick.
      await tester.pumpWidget(build('slow', const IconTrimDraw()));
      expect(painter<IconEffectPainter>(tester).effect, const Still());
      expect(progress(tester), closeTo(0.5, 1e-9));
      await tester.pumpAndSettle();
      expect(ends, 0, reason: 'nobody is waiting for the old one any more');
      gate.open('slow');
      await tester.pump();
      await tester.pump();
      expect(painter<IconEffectPainter>(tester).effect, const IconTrimDraw());
      await tester.pumpAndSettle();
      expect(ends, 1);
    });

    testWidgets('stopped, it comes back to rest without a jump', (
      tester,
    ) async {
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      for (final (effect, at) in const <(IconEffect, int)>[
        (IconBreathe(), 1500),
        (IconSpin3D(loops: true), 500),
        (IconSpin3D.idleTilt(), 1000),
        (IconTrimDraw(), 300),
        (IconTrimDraw(reversed: true), 300),
      ]) {
        await tester.pumpWidget(
          host(
            IconicAnimatedIcon(Icons.heart, effect: effect, controller: remote),
          ),
        );
        await tester.pump();
        await tester.pump(Duration(milliseconds: at));
        final there = progress(tester);
        remote.stop();
        expect(progress(tester), there, reason: '$effect');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 8));
        expect(progress(tester), isNot(there), reason: '$effect');
        expect(progress(tester), closeTo(there, 0.3), reason: '$effect');
        // Over before anyone would call it slow.
        await tester.pump(const Duration(milliseconds: 120));
        final rest = await inkOf(tester, painter(tester));
        final still = await inkOf(tester, _stillPainter(Icons.heart));
        expect(rest.differenceFrom(still), lessThan(0.002), reason: '$effect');
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a loop sets off from how the icon rests', (tester) async {
      await tester.pumpWidget(
        host(
          const IconicAnimatedIcon(Icons.menu, effect: IconSpin3D.idleTilt()),
        ),
      );
      expect(progress(tester), 0.5, reason: 'facing forward');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('waits whole to be erased, and is gone in the end', (
      tester,
    ) async {
      const erase = IconTrimDraw(reversed: true, duration: ms200);
      final whole = await inkOf(tester, _stillPainter(Icons.menu));
      Widget build({required bool autoplay, bool reduced = false}) => host(
        IconicAnimatedIcon(Icons.menu, effect: erase, autoplay: autoplay),
        reduced: reduced,
      );
      await tester.pumpWidget(build(autoplay: false));
      final waiting = await inkOf(tester, painter(tester));
      expect(waiting.differenceFrom(whole), lessThan(0.002));
      for (final reduced in const <bool>[false, true]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(build(autoplay: true, reduced: reduced));
        await tester.pumpAndSettle();
        expect((await inkOf(tester, painter(tester))).amount, 0);
      }
    });

    testWidgets('answers whichever controller it has now', (tester) async {
      final one = IconicAnimatedIconController();
      final two = IconicAnimatedIconController();
      addTearDown(one.dispose);
      addTearDown(two.dispose);
      Widget build(IconicAnimatedIconController remote) => host(
        IconicAnimatedIcon(
          Icons.menu,
          effect: const Still(),
          controller: remote,
          autoplay: false,
        ),
      );
      await tester.pumpWidget(build(one));
      await tester.pumpWidget(build(two));
      one.play();
      expect(progress(tester), 0.5);
      expect((one.epoch, two.epoch), (1, 0));
      two.play();
      expect(progress(tester), 0);
      await tester.pumpAndSettle();
      expect(progress(tester), 1);
    });

    testWidgets('a blink asks for no frames between blinks', (tester) async {
      const blink = IconBlink();
      await tester.pumpWidget(
        host(const IconicAnimatedIcon(Icons.menu, effect: blink)),
      );
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
      final beat = blink.duration * blink.stillFrom;
      await tester.pump(beat + const Duration(milliseconds: 20));
      await tester.pump();
      // The eyes are open and will be for seconds: nothing to draw.
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(blink.duration - beat);
      expect(tester.binding.hasScheduledFrame, isTrue);
      // Leaving the tree mid-wait leaves no timer behind; the test checks.
      await tester.pump(beat + const Duration(milliseconds: 20));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a late answer for an icon it no longer shows is ignored', (
      tester,
    ) async {
      final gate = Gate();
      Widget build(String icon) =>
          host(IconicAnimatedIcon(icon, effect: const Still()));
      await tester.pumpWidget(build('slow'));
      await tester.pumpWidget(build(Icons.menu));
      final shown = painter<IconEffectPainter>(tester).geom;
      gate.open('slow');
      await tester.pumpAndSettle();
      expect(painter<IconEffectPainter>(tester).geom, same(shown));
    });

    testWidgets('keeps its place, and says once if there is nothing to come', (
      tester,
    ) async {
      final gate = Gate();
      await tester.pumpWidget(
        host(const IconicAnimatedIcon('slow broken', effect: Still())),
      );
      expect(
        tester.getSize(find.byType(IconicAnimatedIcon)),
        const Size.square(24),
      );
      gate.open('slow broken');
      await tester.pump();
      // Two reports would come out as one string about both.
      expect(tester.takeException(), isStateError);
    });

    testWidgets('can go at any moment', (tester) async {
      final gate = Gate();
      await tester.pumpWidget(
        host(const IconicAnimatedIcon('slow', effect: Still())),
      );
      await tester.pumpWidget(const SizedBox());
      gate.open('slow');
      await tester.pump();
      await tester.pumpWidget(
        host(const IconicAnimatedIcon(Icons.menu, effect: Still())),
      );
      await tester.pump(ms100);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  });

  group('IconicMorph', () {
    const plan = IconMorphPlan(duration: ms200);

    testWidgets('plays forwards and, reversed, backwards', (tester) async {
      var ends = 0;
      Widget build(bool reverse) => host(
        IconicMorph(
          Icons.menu,
          Icons.close,
          key: ValueKey(reverse),
          plan: plan,
          reverse: reverse,
          onEnd: () => ends++,
        ),
      );
      await tester.pumpWidget(build(false));
      expect(progress(tester), 0);
      await tester.pumpAndSettle();
      expect((progress(tester), ends), (1, 1));
      await tester.pumpWidget(build(true));
      expect(progress(tester), 1);
      await tester.pumpAndSettle();
      expect((progress(tester), ends), (0, 2));
    });

    testWidgets('turned round in mid-air it carries on from where it is', (
      tester,
    ) async {
      Widget build(bool reverse) => host(
        IconicMorph(Icons.menu, Icons.close, plan: plan, reverse: reverse),
      );
      await tester.pumpWidget(build(false));
      await tester.pump();
      await tester.pump(ms100);
      final there = progress(tester);
      expect(there, closeTo(0.5, 1e-9));
      final before = await inkOf(tester, painter(tester));

      await tester.pumpWidget(build(true));
      expect(progress(tester), there);
      // Not only the clock but the picture: the same frame, about to go back.
      final after = await inkOf(tester, painter(tester));
      expect(after.differenceFrom(before), 0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(progress(tester), lessThan(there));

      // And round again.
      final here = progress(tester);
      await tester.pumpWidget(build(false));
      expect(progress(tester), here);
      await tester.pumpAndSettle();
      expect(progress(tester), 1);

      // From rest it sets off properly, easing the right way round.
      await tester.pumpWidget(build(true));
      expect(painter<IconicMorphPainter>(tester).reverse, isTrue);
      await tester.pumpAndSettle();
      expect(progress(tester), 0);
    });

    testWidgets('a play that comes before the icons do is not lost', (
      tester,
    ) async {
      final gate = Gate();
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      await tester.pumpWidget(
        host(
          IconicMorph(
            Icons.menu,
            'slow',
            plan: plan,
            controller: remote,
            autoplay: false,
          ),
        ),
      );
      remote.play();
      gate.open('slow');
      await tester.pumpAndSettle();
      expect(progress(tester), 1);
    });

    testWidgets('scrub holds the frame, whatever else is asked', (
      tester,
    ) async {
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      Widget build(double at) => host(
        IconicMorph(Icons.menu, Icons.close, scrub: at, controller: remote),
      );
      await tester.pumpWidget(build(0.3));
      expect(progress(tester), 0.3);
      remote.play();
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      final before = painter<IconicMorphPainter>(tester);
      await tester.pumpWidget(build(0.6));
      expect(progress(tester), 0.6);
      expect(painter<IconicMorphPainter>(tester).shouldRepaint(before), isTrue);
    });

    testWidgets('let go of, it goes on from where it was held', (tester) async {
      for (final (autoplay, end) in const [(true, 1.0), (false, 0.0)]) {
        var ends = 0;
        Widget build(double? at) => host(
          IconicMorph(
            Icons.menu,
            Icons.close,
            plan: plan,
            scrub: at,
            autoplay: autoplay,
            onEnd: () => ends++,
          ),
        );
        await tester.pumpWidget(build(0));
        await tester.pumpWidget(build(0.7));
        await tester.pumpWidget(build(null));
        expect(progress(tester), 0.7);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(progress(tester), isNot(0.7));
        await tester.pumpAndSettle();
        expect(progress(tester), end);
        expect(ends, autoplay ? 1 : 0);
        // Taken hold of in mid-air, it stops there and then.
        await tester.pumpWidget(build(0.2));
        await tester.pumpWidget(build(null));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pumpWidget(build(0.4));
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(ends, autoplay ? 1 : 0);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('reversed while it is held, it looks as if it always was', (
      tester,
    ) async {
      Widget build({required bool reverse}) => host(
        IconicMorph(Icons.menu, Icons.close, scrub: 0.4, reverse: reverse),
      );
      await tester.pumpWidget(build(reverse: true));
      final fresh = await inkOf(tester, painter(tester));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(build(reverse: false));
      await tester.pumpWidget(build(reverse: true));
      final changed = await inkOf(tester, painter(tester));
      expect(changed.differenceFrom(fresh), 0);
    });

    testWidgets('stopped, it plays back to the icon it starts from', (
      tester,
    ) async {
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      var ends = 0;
      await tester.pumpWidget(
        host(
          IconicMorph(
            Icons.menu,
            Icons.close,
            plan: plan,
            controller: remote,
            onEnd: () => ends++,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(ms100);
      remote.stop();
      expect(progress(tester), closeTo(0.5, 1e-9));
      await tester.pumpAndSettle();
      expect((progress(tester), ends), (0, 0));
    });

    testWidgets('a plan that comes with new icons waits for them', (
      tester,
    ) async {
      final gate = Gate();
      const other = IconMorphPlan(duration: ms200, flipStart: 0.9);
      await tester.pumpWidget(
        host(const IconicMorph(Icons.menu, Icons.close, plan: plan)),
      );
      await tester.pumpWidget(
        host(const IconicMorph(Icons.menu, 'slow', plan: other)),
      );
      expect(painter<IconicMorphPainter>(tester).plan, plan);
      gate.open('slow');
      await tester.pumpAndSettle();
      expect(painter<IconicMorphPainter>(tester).plan, other);
    });

    testWidgets('an icon with nothing in it is reported, and shown as it is', (
      tester,
    ) async {
      await tester.pumpWidget(host(const IconicMorph(Icons.menu, _nothing)));
      expect(tester.takeException(), isArgumentError);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(
        tester.widget<IconImage>(find.byType(IconImage)).asset,
        Icons.menu,
      );
    });

    testWidgets('under reduced motion it is simply the other icon', (
      tester,
    ) async {
      for (final (reverse, end) in [(false, 1.0), (true, 0.0)]) {
        await tester.pumpWidget(
          host(
            IconicMorph(
              Icons.menu,
              Icons.close,
              key: ValueKey(reverse),
              reverse: reverse,
            ),
            reduced: true,
          ),
        );
        expect(progress(tester), end);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
      }
    });

    testWidgets('a new pair of icons morphs afresh', (tester) async {
      Widget build(String to) => host(IconicMorph(Icons.menu, to, plan: plan));
      await tester.pumpWidget(build(Icons.close));
      await tester.pumpAndSettle();
      await tester.pumpWidget(build(Icons.heart));
      expect(progress(tester), 0);
      await tester.pumpAndSettle();
      expect(progress(tester), 1);
    });

    testWidgets('the svg constructor the README always promised exists', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const IconicMorph.svg(Icons.menu, Icons.close)),
      );
      await tester.pumpAndSettle();
      expect(progress(tester), 1);
    });
  });

  group('IconicShapeMorph', () {
    testWidgets('plays, turns round, and stops back at the start', (
      tester,
    ) async {
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      Widget build({bool reverse = false}) => host(
        IconicShapeMorph(
          Icons.heart,
          Icons.heartSolid,
          duration: ms200,
          reverse: reverse,
          controller: remote,
        ),
      );
      await tester.pumpWidget(build());
      expect(progress(tester), 0, reason: 'ready on the first frame');
      await tester.pumpAndSettle();
      expect(progress(tester), 1);

      remote.stop();
      await tester.pump();
      await tester.pump(ms100);
      expect(progress(tester), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(progress(tester), 0);

      await tester.pumpWidget(build(reverse: true));
      await tester.pumpAndSettle();
      expect(progress(tester), 0);
    });

    testWidgets('play does not animate under reduced motion', (tester) async {
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      await tester.pumpWidget(
        host(
          IconicShapeMorph(
            Icons.heart,
            Icons.heartSolid,
            controller: remote,
            autoplay: false,
          ),
          reduced: true,
        ),
      );
      expect(progress(tester), 0);
      remote.play();
      await tester.pump();
      expect(progress(tester), 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a late answer for an old pair is ignored', (tester) async {
      final gate = Gate();
      await tester.pumpWidget(
        host(const IconicShapeMorph(Icons.menu, 'slow', duration: ms200)),
      );
      await tester.pumpWidget(
        host(const IconicShapeMorph(Icons.menu, Icons.close, duration: ms200)),
      );
      final shown = painter<ShapeMorphPainter>(tester).geometry;
      gate.open('slow');
      await tester.pumpAndSettle();
      expect(painter<ShapeMorphPainter>(tester).geometry, same(shown));
    });
  });

  group('reduced motion', () {
    /// One of everything that plays, told to [play] by itself or to wait for
    /// [remote].
    Map<String, Widget> players({
      required VoidCallback onEnd,
      bool play = true,
      IconicAnimatedIconController? remote,
    }) => <String, Widget>{
      'effect': IconicAnimatedIcon(
        Icons.menu,
        effect: const Still(),
        autoplay: play,
        controller: remote,
        onEnd: onEnd,
      ),
      'morph': IconicMorph(
        Icons.menu,
        Icons.close,
        plan: const IconMorphPlan(duration: ms200),
        autoplay: play,
        controller: remote,
        onEnd: onEnd,
      ),
      'shape morph': IconicShapeMorph(
        Icons.menu,
        Icons.close,
        duration: ms200,
        autoplay: play,
        controller: remote,
        onEnd: onEnd,
      ),
    };

    /// Turns iOS's own Reduce Motion on, or off again.
    void onAnIPhone(WidgetTester tester, {required bool reduced}) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(reduceMotion: reduced);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }

    testWidgets('is heeded the way iOS asks for it, and as it changes', (
      tester,
    ) async {
      onAnIPhone(tester, reduced: true);
      late bool reduced;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) {
              reduced = IconMotion.reduced(context);
              return const IconicAnimatedIcon(
                Icons.menu,
                effect: IconSpin3D(loops: true),
              );
            },
          ),
        ),
      );
      expect(reduced, isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
      onAnIPhone(tester, reduced: false);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
      onAnIPhone(tester, reduced: true);
      await tester.pump();
      expect(progress(tester), 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('does not end what was never begun', (tester) async {
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      var ends = 0;
      for (final MapEntry(key: name, value: widget)
          in players(
            onEnd: () => ends++,
            play: false,
            remote: remote,
          ).entries) {
        await tester.pumpWidget(host(widget));
        final waiting = progress(tester);
        await tester.pumpWidget(host(widget, reduced: true));
        await tester.pump(ms200);
        expect(progress(tester), waiting, reason: name);
        expect(ends, 0, reason: name);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('finishes what is under way, and does not play it again', (
      tester,
    ) async {
      var ends = 0;
      for (final MapEntry(key: name, value: widget)
          in players(onEnd: () => ends++).entries) {
        ends = 0;
        await tester.pumpWidget(host(widget));
        await tester.pump();
        await tester.pump(ms100);
        await tester.pumpWidget(host(widget, reduced: true));
        expect(progress(tester), 1, reason: name);
        await tester.pump(ms200);
        expect(ends, 1, reason: name);
        await tester.pumpWidget(host(widget));
        await tester.pump(ms200);
        expect((progress(tester), ends), (1, 1), reason: name);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('an icon sent back whenever it arrives does not flash', (
      tester,
    ) async {
      var turns = 0;
      await tester.pumpWidget(
        host(
          reduced: true,
          StatefulBuilder(
            builder:
                (context, setState) => IconicMorph(
                  Icons.menu,
                  Icons.close,
                  plan: const IconMorphPlan(duration: ms200),
                  reverse: turns.isOdd,
                  onEnd: () => setState(() => turns++),
                ),
          ),
        ),
      );
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(turns, 4, reason: 'in 960 ms, at 200 ms a turn');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an effect that is new says when it would have ended', (
      tester,
    ) async {
      var ends = 0;
      Widget build(int id) => host(
        IconicAnimatedIcon(
          Icons.menu,
          effect: Still(id: id),
          onEnd: () => ends++,
        ),
        reduced: true,
      );
      await tester.pumpWidget(build(1));
      await tester.pump(ms200);
      await tester.pumpWidget(build(2));
      await tester.pump(ms200);
      expect(ends, 2);
    });
  });

  testWidgets('hot reload shows what became of an edited icon', (tester) async {
    var edits = 0;
    IconGeometry.resolver =
        (icon) async => (
          viewBox: 24.0,
          isFill: false,
          pathData: <String>['M4 12h${2 + edits}'],
        );
    // One of each widget, all showing the same file.
    for (final widget in const <Widget>[
      IconImage.asset('a.svg'),
      IconicAnimatedIcon('a.svg', effect: Still()),
      IconicBlurSwap('a.svg'),
      IconicMorph('a.svg', 'a.svg'),
      IconicShapeMorph('a.svg', 'a.svg'),
      IconicMorphHero('a.svg'),
    ]) {
      await tester.pumpWidget(host(widget));
      await tester.pumpAndSettle();
      Future<double> width() async =>
          (await inkOf(tester, painter<CustomPainter>(tester))).bounds.width;
      final before = await width();
      edits += 2;
      tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(await width(), closeTo(before + 8, 1.1), reason: '$widget');
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('toggles', () {
    final toggles = <String, Widget Function(bool isOn)>{
      'IconicMorph':
          (isOn) => IconicMorph.toggle(
            off: Icons.menu,
            on: Icons.close,
            isOn: isOn,
            plan: const IconMorphPlan(duration: ms200),
          ),
      'IconicShapeMorph':
          (isOn) => IconicShapeMorph.toggle(
            off: Icons.menu,
            on: Icons.close,
            isOn: isOn,
            duration: ms200,
          ),
    };
    for (final MapEntry(key: name, value: build) in toggles.entries) {
      testWidgets('$name shows its state, and moves only when it changes', (
        tester,
      ) async {
        for (final isOn in const [false, true]) {
          await tester.pumpWidget(host(build(isOn)));
          expect(progress(tester), isOn ? 1 : 0);
          expect(tester.binding.hasScheduledFrame, isFalse);
          await tester.pumpWidget(const SizedBox());
        }
        await tester.pumpWidget(host(build(false)));
        await tester.pumpWidget(host(build(true)));
        await tester.pump();
        await tester.pump(ms100);
        expect(progress(tester), closeTo(0.5, 1e-9));
        // Changed back half way: from here, not from an end.
        await tester.pumpWidget(host(build(false)));
        expect(progress(tester), closeTo(0.5, 1e-9));
        await tester.pumpAndSettle();
        expect(progress(tester), 0);
        await tester.pumpWidget(host(build(true)));
        await tester.pumpAndSettle();
        expect(progress(tester), 1);
        // And under reduced motion it changes without moving.
        await tester.pumpWidget(host(build(true), reduced: true));
        await tester.pumpWidget(host(build(false), reduced: true));
        expect(progress(tester), 0);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
      });
    }

    testWidgets('a solid toggle stands in in the colour of its state', (
      tester,
    ) async {
      final gate = Gate();
      Widget build({required bool isOn}) => host(
        IconicShapeMorph.toggle(
          off: 'slow',
          on: Icons.heartSolid,
          isOn: isOn,
          color: const Color(0xFF111111),
          colorEnd: const Color(0xFFEE0000),
        ),
      );
      IconImage image() => tester.widget<IconImage>(find.byType(IconImage));
      await tester.pumpWidget(build(isOn: false));
      expect(image().color, const Color(0xFF111111));
      await tester.pumpWidget(build(isOn: true));
      expect(image().asset, Icons.heartSolid);
      expect(image().color, const Color(0xFFEE0000));

      gate.open('slow');
      await tester.pump();
      await tester.pump();
      expect(progress(tester), 1, reason: 'it was on all along');
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a toggle still loading stands in as its state', (
      tester,
    ) async {
      Gate();
      for (final (isOn, icon) in const [(false, Icons.menu), (true, 'slow')]) {
        await tester.pumpWidget(
          host(IconicMorph.toggle(off: Icons.menu, on: 'slow', isOn: isOn)),
        );
        expect(tester.widget<IconImage>(find.byType(IconImage)).asset, icon);
      }
    });
  });

  group('IconicMorphHero', () {
    const plan = IconMorphPlan(duration: ms200);
    late int settled;
    setUp(() => settled = 0);

    Widget hero(
      String icon, {
      bool reverse = false,
      IconEffect? intro,
      IconEffect? idle,
      IconEffect? action,
      IconicAnimatedIconController? remote,
      Widget? Function(String)? rest,
      bool reduced = false,
    }) => host(
      IconicMorphHero(
        icon,
        plan: plan,
        reverse: reverse,
        intro: intro,
        idle: idle,
        actionEffect: action,
        actionController: remote,
        restBuilder: rest,
        onSettled: () => settled++,
      ),
      reduced: reduced,
    );

    testWidgets('answers to a new controller, and no longer to the old one', (
      tester,
    ) async {
      final old = IconicAnimatedIconController();
      final fresh = IconicAnimatedIconController();
      addTearDown(old.dispose);
      addTearDown(fresh.dispose);
      const action = Still(id: 7);
      await tester.pumpWidget(hero(Icons.menu, action: action, remote: old));
      await tester.pumpWidget(hero(Icons.menu, action: action, remote: fresh));
      old.play();
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      fresh.play();
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('asked for calm in mid-air, it lands, and says so', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pump();
      settled = 0;
      await tester.pumpWidget(hero(Icons.close));
      await tester.pump();
      await tester.pump(ms100);
      expect(painter<CustomPainter>(tester), isA<IconicMorphPainter>());
      await tester.pumpWidget(hero(Icons.close, reduced: true));
      await tester.pump();
      final ink = await inkOf(tester, painter(tester));
      final close = await inkOf(tester, _stillPainter(Icons.close));
      expect(ink.differenceFrom(close), lessThan(0.002));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(ms200);
      expect(settled, 1);
    });

    testWidgets(
      'an icon that cannot be had leaves it where it is, and says so',
      (tester) async {
        Gate().open('slow broken');
        await tester.pumpWidget(hero(Icons.menu));
        await tester.pump();
        settled = 0;
        for (final broken in ['slow broken', '<svg><path d="M1 1Lx"/></svg>']) {
          settled = 0;
          await tester.pumpWidget(hero(broken));
          await tester.pump();
          await tester.pump();
          expect(tester.takeException(), isNotNull);
          await tester.pump();
          expect(settled, 1);
          final ink = await inkOf(tester, painter(tester));
          final menu = await inkOf(tester, _stillPainter(Icons.menu));
          expect(ink.differenceFrom(menu), 0);
        }
        // And it is none the worse for it.
        await tester.pumpWidget(hero(Icons.close));
        await tester.pumpAndSettle();
        expect(settled, 2);
      },
    );

    testWidgets('a first icon that cannot be had holds nobody up either', (
      tester,
    ) async {
      Gate().open('slow broken');
      await tester.pumpWidget(hero('slow broken', intro: const Still()));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isStateError);
      expect(settled, 1);
      await tester.pumpWidget(hero(Icons.close));
      await tester.pumpAndSettle();
      final ink = await inkOf(tester, painter(tester));
      final close = await inkOf(tester, _stillPainter(Icons.close));
      expect(ink.differenceFrom(close), 0);
      expect(settled, 2);
    });

    testWidgets('settles, morphs on change, and settles again', (tester) async {
      await tester.pumpWidget(hero(Icons.menu));
      expect(settled, 1);
      final element = tester.element(find.byType(CustomPaint));
      await tester.pumpWidget(hero(Icons.close));
      expect(painter<CustomPainter>(tester), isA<IconicMorphPainter>());
      await tester.pumpAndSettle();
      expect(settled, 2);
      expect(painter<CustomPainter>(tester), isNot(isA<IconicMorphPainter>()));
      expect(
        tester.element(find.byType(CustomPaint)),
        same(element),
        reason: 'one element throughout, nothing to flicker',
      );
    });

    testWidgets('changed back in mid-air, it turns round on the spot', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpWidget(hero(Icons.close));
      await tester.pump();
      await tester.pump(ms100);
      final there = progress(tester);
      final route = painter<IconicMorphPainter>(tester).geom;
      await tester.pumpWidget(hero(Icons.menu));
      expect(progress(tester), there);
      expect(painter<IconicMorphPainter>(tester).geom, same(route));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(progress(tester), lessThan(there));
      await tester.pumpAndSettle();
      expect(settled, 2, reason: 'it came to rest, back where it was');
      // …and it really is back: the next change morphs from there.
      await tester.pumpWidget(hero(Icons.close));
      expect(
        painter<IconicMorphPainter>(tester).geom.from,
        same(IconGeometry.peek(Icons.menu)),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('a third icon follows on, and only the last is a rest', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpWidget(hero(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpWidget(hero(Icons.heart));
      await tester.pumpAndSettle();
      expect(settled, 2);
      expect(painter<CustomPainter>(tester), isNot(isA<IconicMorphPainter>()));
      await tester.pumpWidget(hero(Icons.menu));
      expect(
        painter<IconicMorphPainter>(tester).geom.from,
        same(IconGeometry.peek(Icons.heart)),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('reversed, it flies the way in backwards', (tester) async {
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpWidget(hero(Icons.close, reverse: true));
      final p = painter<IconicMorphPainter>(tester);
      expect(p.reverse, isTrue);
      expect(p.geom.to, same(IconGeometry.peek(Icons.menu)));
      expect(progress(tester), 1);
      await tester.pumpAndSettle();
      expect(settled, 2);
    });

    testWidgets('waits for a slow icon with the old one still up', (
      tester,
    ) async {
      final gate = Gate();
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpWidget(hero('slow'));
      expect(painter<CustomPainter>(tester), isNot(isA<IconicMorphPainter>()));
      gate.open('slow');
      await tester.pump();
      await tester.pump();
      await tester.pump(ms100);
      // The whole morph plays, however long the wait was.
      expect(progress(tester), closeTo(0.5, 0.01));
      await tester.pumpAndSettle();
      expect(settled, 2);
    });

    testWidgets('changed back before the slow icon arrived, it stays put', (
      tester,
    ) async {
      final gate = Gate();
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpWidget(hero('slow'));
      await tester.pumpWidget(hero(Icons.menu));
      gate.open('slow');
      await tester.pumpAndSettle();
      expect(painter<CustomPainter>(tester), isNot(isA<IconicMorphPainter>()));
    });

    testWidgets('plays its intro first, and survives losing it half way', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu, intro: const Still(id: 1)));
      expect(settled, 0);
      await tester.pump();
      await tester.pump(ms100);
      expect(painter<IconEffectPainter>(tester).effect, const Still(id: 1));
      await tester.pumpWidget(hero(Icons.menu));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(settled, 1);
    });

    testWidgets('plays an action on the spot, without calling it an arrival', (
      tester,
    ) async {
      final remote = IconicAnimatedIconController();
      addTearDown(remote.dispose);
      await tester.pumpWidget(
        hero(Icons.menu, action: const Still(id: 2), remote: remote),
      );
      remote.play();
      await tester.pump();
      expect(painter<IconEffectPainter>(tester).effect, const Still(id: 2));
      await tester.pumpAndSettle();
      expect(settled, 1);
    });

    testWidgets('idles at rest, and changes what it does when told', (
      tester,
    ) async {
      await tester.pumpWidget(
        hero(Icons.menu, idle: const Still(loops: true, id: 3)),
      );
      await tester.pump(ms100);
      expect(painter<IconEffectPainter>(tester).effect, isA<Still>());
      final at = progress(tester);
      await tester.pumpWidget(
        hero(Icons.menu, idle: const Still(loops: true, id: 3)),
      );
      expect(progress(tester), at, reason: 'the same idle is not restarted');
      await tester.pumpWidget(hero(Icons.menu));
      expect(painter<CustomPainter>(tester), isNot(isA<IconEffectPainter>()));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('hands over to a resting widget of yours', (tester) async {
      Widget? rest(String icon) =>
          icon == Icons.close ? const SizedBox(key: ValueKey('mine')) : null;
      await tester.pumpWidget(hero(Icons.menu, rest: rest));
      expect(find.byKey(const ValueKey('mine')), findsNothing);
      await tester.pumpWidget(hero(Icons.close, rest: rest));
      expect(painter<CustomPainter>(tester), isA<IconicMorphPainter>());
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mine')), findsOneWidget);
    });

    testWidgets('lands at once when motion is reduced in mid-air', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpAndSettle();
      await tester.pumpWidget(hero(Icons.close));
      await tester.pump();
      await tester.pump(ms100);
      expect(painter<CustomPainter>(tester), isA<IconicMorphPainter>());
      await tester.pumpWidget(hero(Icons.close, reduced: true));
      await tester.pump();
      expect(painter<CustomPainter>(tester), isNot(isA<IconicMorphPainter>()));
      expect(settled, 2);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('given another icon before its first came, it shows that', (
      tester,
    ) async {
      final gate = Gate();
      await tester.pumpWidget(hero('slow'));
      expect(settled, 0);
      await tester.pumpWidget(hero(Icons.close));
      await tester.pump();
      expect(settled, 1);
      final shown = painter<CustomPainter>(tester);
      gate.open('slow');
      await tester.pumpAndSettle();
      expect(painter<CustomPainter>(tester).shouldRepaint(shown), isFalse);
      expect(settled, 1);
    });

    testWidgets('an endless intro gets one round', (tester) async {
      await tester.pumpWidget(
        hero(Icons.menu, intro: const Still(loops: true)),
      );
      await tester.pump();
      await tester.pump(ms100);
      expect(progress(tester), closeTo(0.5, 1e-9));
      await tester.pumpAndSettle();
      expect(settled, 1);
      expect(painter<CustomPainter>(tester), isNot(isA<IconEffectPainter>()));
    });

    group('and its controller', () {
      late IconicAnimatedIconController remote;
      setUp(() => remote = IconicAnimatedIconController());
      tearDown(() => remote.dispose());

      const action = Still(id: 9);
      IconEffect? playing(WidgetTester tester) =>
          switch (painter<CustomPainter>(tester)) {
            final IconEffectPainter p => p.effect,
            _ => null,
          };

      testWidgets('plays once it can, if it was asked while it could not', (
        tester,
      ) async {
        final gate = Gate();
        await tester.pumpWidget(hero('slow', action: action, remote: remote));
        remote.play();
        gate.open('slow');
        await tester.pump();
        await tester.pump();
        expect(playing(tester), action);
        await tester.pumpAndSettle();
        // In mid-air it can wait for the landing, too.
        await tester.pumpWidget(
          hero(Icons.close, action: action, remote: remote),
        );
        await tester.pump(ms100);
        remote.play();
        expect(painter<CustomPainter>(tester), isA<IconicMorphPainter>());
        await tester.pump(ms200);
        await tester.pump();
        expect(playing(tester), action);
        await tester.pumpAndSettle();
        expect(playing(tester), isNull);
        expect(settled, 2);
      });

      testWidgets('stops when told, and starts over when told again', (
        tester,
      ) async {
        await tester.pumpWidget(
          hero(Icons.menu, action: action, remote: remote),
        );
        remote.play();
        await tester.pump();
        await tester.pump(ms100);
        expect(progress(tester), closeTo(0.5, 1e-9));
        remote.play();
        expect(progress(tester), 0);
        await tester.pump();
        await tester.pump(ms100);
        remote.stop();
        await tester.pumpAndSettle();
        expect(playing(tester), isNull);
        expect(settled, 1);
      });

      testWidgets(
        'a second press before the first is under way is the same one',
        (tester) async {
          await tester.pumpWidget(
            hero(
              Icons.menu,
              action: action,
              remote: remote,
              idle: const IconBreathe(),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          remote
            ..play()
            ..play();
          expect(playing(tester), const IconBreathe(), reason: 'breathing out');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 130));
          await tester.pump();
          expect(playing(tester), action);
          await tester.pump(ms200 + const Duration(milliseconds: 1));
          await tester.pump();
          expect(
            playing(tester),
            const IconBreathe(),
            reason: 'once is enough',
          );
          // Told to stop before it has begun, it does not begin.
          await tester.pump(const Duration(seconds: 1));
          remote
            ..play()
            ..stop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 130));
          await tester.pump();
          expect(playing(tester), const IconBreathe());
          await tester.pumpWidget(const SizedBox());
        },
      );

      testWidgets('a loop of an action goes round once, over a blink as well', (
        tester,
      ) async {
        const beat = IconWeightPulse.heartbeat(); // out in 1.6 s, back in 1.6 s
        await tester.pumpWidget(
          hero(
            Icons.menu,
            action: beat,
            remote: remote,
            idle: const IconBlink(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 2)); // between two blinks
        remote.play();
        await tester.pump();
        expect(playing(tester), beat);
        var before = await inkOf(tester, painter(tester));
        var frames = 0;
        while (playing(tester) == beat && frames < 60) {
          await tester.pump(const Duration(milliseconds: 80));
          final now = await inkOf(tester, painter(tester));
          expect(now.differenceFrom(before), lessThan(0.12));
          before = now;
          frames++;
        }
        expect(frames, closeTo(41, 2), reason: 'out and back, once');
        expect(playing(tester), const IconBlink());
        await tester.pumpWidget(const SizedBox());
      });
    });

    testWidgets('sets off from whatever it was doing, without a jump', (
      tester,
    ) async {
      for (final (idle, intro, at) in const <(IconEffect?, IconEffect?, int)>[
        (IconBreathe(amplitude: 0.1), null, 1500),
        (IconSpin3D.idleTilt(), null, 1200),
        (IconWeightPulse.heartbeat(), null, 1500),
        (null, IconTrimDraw(), 400),
      ]) {
        await tester.pumpWidget(hero(Icons.heart, idle: idle, intro: intro));
        await tester.pump();
        await tester.pump(Duration(milliseconds: at));
        var before = await inkOf(tester, painter(tester));
        final whole = (await inkOf(tester, _stillPainter(Icons.heart))).amount;
        await tester.pumpWidget(hero(Icons.close, idle: idle, intro: intro));
        for (var i = 0; i < 20; i++) {
          final now = await inkOf(tester, painter(tester));
          final change =
              now.differenceFrom(before) *
              math.max(now.amount, before.amount) /
              whole;
          expect(change, lessThan(0.45), reason: '$idle $intro, frame $i');
          before = now;
          await tester.pump(const Duration(milliseconds: 8));
        }
        expect(painter<CustomPainter>(tester), isA<IconicMorphPainter>());
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('changed back while it takes its leave, it stays', (
      tester,
    ) async {
      const idle = IconBreathe();
      await tester.pumpWidget(hero(Icons.menu, idle: idle));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(hero(Icons.close, idle: idle));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpWidget(hero(Icons.menu, idle: idle));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(painter<IconEffectPainter>(tester).effect, idle);
      expect(settled, 1);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an intro cut short by reduced motion counts as an arrival', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu, intro: const Still()));
      await tester.pump(ms100);
      expect(settled, 0);
      await tester.pumpWidget(
        hero(Icons.menu, intro: const Still(), reduced: true),
      );
      await tester.pump();
      expect(settled, 1);
    });

    testWidgets('does not idle behind a widget of yours', (tester) async {
      await tester.pumpWidget(
        hero(
          Icons.menu,
          idle: const IconBreathe(),
          rest: (_) => const SizedBox.square(dimension: 24),
        ),
      );
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('an icon with nothing in it is shown, and reported', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpWidget(hero(_nothing));
      expect(tester.takeException(), isArgumentError);
      await tester.pump();
      expect(find.byType(ErrorWidget), findsNothing);
      expect((await inkOf(tester, painter(tester))).amount, 0);
      expect(settled, 2);
    });

    testWidgets('under reduced motion each icon just appears', (tester) async {
      await tester.pumpWidget(
        hero(Icons.menu, intro: const Still(), reduced: true),
      );
      expect(settled, 0);
      await tester.pump(ms200);
      expect(settled, 1, reason: 'when the intro would have been over');
      await tester.pumpWidget(hero(Icons.close, reduced: true));
      expect(painter<CustomPainter>(tester), isNot(isA<IconicMorphPainter>()));
      await tester.pumpWidget(hero(Icons.heart, reduced: true));
      await tester.pump(ms200);
      expect(settled, 2, reason: 'not for the one it only passed through');
    });
  });

  group('IconicMorphSequence', () {
    const icons = [Icons.menu, Icons.close, Icons.heart];
    const dwell = Duration(milliseconds: 300);

    Widget sequence({
      List<String> list = icons,
      bool loop = true,
      bool autoplay = true,
    }) => host(
      IconicMorphSequence(
        list,
        loop: loop,
        autoplay: autoplay,
        dwell: dwell,
        planFor: (_) => const IconMorphPlan(duration: ms200),
      ),
    );

    String shown(WidgetTester tester) =>
        tester.widget<IconicMorphHero>(find.byType(IconicMorphHero)).icon;

    Future<void> step(WidgetTester tester) async {
      await tester.pump(dwell);
      await tester.pump();
      // An animation is over on the first tick past its duration, not on it.
      await tester.pump(ms200 + const Duration(milliseconds: 1));
      await tester.pump();
    }

    testWidgets('goes round, or stops at the end', (tester) async {
      await tester.pumpWidget(sequence());
      final seen = [shown(tester)];
      for (var i = 0; i < 3; i++) {
        await step(tester);
        seen.add(shown(tester));
      }
      expect(seen, [...icons, icons.first]);
      await tester.pumpWidget(const SizedBox());

      await tester.pumpWidget(sequence(loop: false));
      for (var i = 0; i < 4; i++) {
        await step(tester);
      }
      expect(shown(tester), icons.last);
      // Told to go round after all, it picks up from there.
      await tester.pumpWidget(sequence());
      await step(tester);
      expect(shown(tester), icons.first);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('can be held and let go', (tester) async {
      await tester.pumpWidget(sequence(autoplay: false));
      await step(tester);
      expect(shown(tester), icons.first);
      await tester.pumpWidget(sequence());
      await step(tester);
      expect(shown(tester), icons[1]);
      await tester.pumpWidget(sequence(autoplay: false));
      await step(tester);
      expect(shown(tester), icons[1]);
    });

    testWidgets('keeps its place when the list changes around it', (
      tester,
    ) async {
      await tester.pumpWidget(sequence());
      await step(tester);
      expect(shown(tester), Icons.close);
      await tester.pumpWidget(sequence(list: [Icons.close, Icons.heart]));
      expect(shown(tester), Icons.close);
      await step(tester);
      expect(shown(tester), Icons.heart);
      await tester.pumpWidget(sequence(list: const []));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(sequence(list: [Icons.menu]));
      expect(shown(tester), Icons.menu);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    });

    /// The icons shown over [time], one after another, under a parent that
    /// rebuilds as [each] says.
    Future<List<String>> watch(
      WidgetTester tester,
      Duration time, {
      Future<void> Function(int frame)? each,
    }) async {
      final seen = <String>[shown(tester)];
      for (var i = 1; i * 20 <= time.inMilliseconds; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (each != null) await each(i);
        if (shown(tester) != seen.last) seen.add(shown(tester));
      }
      return seen;
    }

    testWidgets('a parent that keeps rebuilding does not hold it up', (
      tester,
    ) async {
      await tester.pumpWidget(sequence());
      final seen = await watch(
        tester,
        const Duration(milliseconds: 1700),
        each: (i) async {
          // A percentage that ticks over, say.
          if (i % 10 == 0) await tester.pumpWidget(sequence());
        },
      );
      expect(seen, [Icons.menu, Icons.close, Icons.heart, Icons.menu]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the same icon twice in a row does not stop it', (
      tester,
    ) async {
      await tester.pumpWidget(
        sequence(list: const [Icons.menu, Icons.menu, Icons.close]),
      );
      // It rests on the menu for two turns, and goes round.
      final seen = await watch(tester, const Duration(milliseconds: 2300));
      expect(seen, [Icons.menu, Icons.close, Icons.menu, Icons.close]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a new list is shown from its first icon, for the full time', (
      tester,
    ) async {
      await tester.pumpWidget(sequence());
      await tester.pump(const Duration(milliseconds: 280)); // nearly time to go
      const other = [Icons.ring, Icons.primitives];
      await tester.pumpWidget(sequence(list: other));
      final seen = await watch(tester, const Duration(milliseconds: 460));
      expect(seen, [Icons.ring]);
      expect(await watch(tester, const Duration(milliseconds: 100)), [
        Icons.ring,
        Icons.primitives,
      ]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the list can be emptied, filled again, and changed in place', (
      tester,
    ) async {
      final list = <String>[...icons];
      await tester.pumpWidget(sequence(list: list));
      await tester.pump(ms100);
      await tester.pumpWidget(sequence(list: const []));
      await tester.pump(dwell);
      expect(find.byType(IconicMorphHero), findsNothing);
      await tester.pumpWidget(sequence(list: list));
      final seen = await watch(tester, const Duration(milliseconds: 900));
      expect(seen.last, Icons.heart);
      list.removeLast();
      await tester.pumpWidget(sequence(list: list));
      expect(shown(tester), Icons.menu);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('goes on from a first icon that will not load', (tester) async {
      Gate().open('slow broken');
      await tester.pumpWidget(
        sequence(list: const ['slow broken', Icons.menu, Icons.heart]),
      );
      final seen = await watch(tester, const Duration(milliseconds: 2300));
      expect(tester.takeException(), isStateError);
      expect(seen.take(4), [
        'slow broken',
        Icons.menu,
        Icons.heart,
        Icons.menu,
      ]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('passes over an icon that will not load, and says so once', (
      tester,
    ) async {
      final gate = Gate()..open('slow broken');
      addTearDown(() => gate.open('slow'));
      await tester.pumpWidget(
        sequence(list: const [Icons.menu, 'slow broken', Icons.heart]),
      );
      final seen = await watch(tester, const Duration(milliseconds: 1700));
      expect(seen, [Icons.menu, Icons.heart, Icons.menu, Icons.heart]);
      expect(tester.takeException(), isStateError);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('hot reload gives an icon that would not load another chance', (
      tester,
    ) async {
      final gate = Gate()..open('slow broken');
      await tester.pumpWidget(
        sequence(list: const [Icons.menu, 'slow broken', Icons.heart]),
      );
      await watch(tester, const Duration(milliseconds: 700));
      expect(tester.takeException(), isStateError);
      // Whatever was wrong with it has been put right.
      IconGeometry.resolver =
          (_) async => (viewBox: 24.0, isFill: false, pathData: ['M4 12h16']);
      tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
      final seen = await watch(tester, const Duration(milliseconds: 1700));
      expect(seen, contains('slow broken'));
      gate.open('slow');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('takes its manners from the registry', (tester) async {
      IconAnimations.register(
        Icons.menu,
        const IconAnimationProfile(intro: Still(id: 7)),
      );
      await tester.pumpWidget(
        host(const IconicMorphSequence([Icons.menu, Icons.close])),
      );
      expect(painter<IconEffectPainter>(tester).effect, const Still(id: 7));
      await tester.pumpWidget(const SizedBox());
    });
  });

  test('every widget says in the inspector what it shows', () {
    String told(Widget widget) => widget.toDiagnosticsNode().toStringDeep();
    expect(
      told(const IconImage.asset('assets/a.svg', color: black, size: 32)),
      allOf(
        contains('IconImage'),
        contains('"assets/a.svg"'),
        contains('32.0'),
      ),
    );
    expect(told(const IconImage.svg(Icons.menu)), contains('"<svg>"'));
    expect(
      told(const IconicAnimatedIcon('a', effect: IconBreathe())),
      contains('effect: IconBreathe('),
    );
    expect(told(const IconicBlurSwap('a')), contains('icon: "a"'));
    for (final isOn in [true, false]) {
      final word = isOn ? ', on' : ', off';
      expect(
        told(IconicMorph.toggle(off: 'a', on: 'b', isOn: isOn)),
        contains('from: "a", to: "b"$word'),
      );
      expect(
        told(IconicShapeMorph.toggle(off: 'a', on: 'b', isOn: isOn)),
        contains('from: "a", to: "b"$word'),
      );
    }
    expect(
      told(const IconicMorph('a', 'b', reverse: true, scrub: 0.5)),
      contains('backwards, scrub: 0.5'),
    );
    expect(
      told(const IconicMorphHero('a', idle: IconBlink())),
      contains('idle: IconBlink('),
    );
    expect(told(const IconicMorphSequence(['a', 'b'])), contains('icons: 2'));
  });

  group('IconAnimations', () {
    const calm = IconAnimationProfile(idle: IconBreathe());
    const busy = IconAnimationProfile(
      intro: IconTrimDraw(),
      idle: IconBlink(),
      morphInto: IconMorphPlan(headLead: 3),
    );

    test('knows each icon it was told of, and has a word for the rest', () {
      IconAnimations.registerAll(const {'a': calm, 'b': busy});
      addTearDown(() => IconAnimations.fallback = const IconAnimationProfile());
      expect(IconAnimations.has('a'), isTrue);
      expect(IconAnimations.has('c'), isFalse);
      expect(IconAnimations.idleFor('a'), const IconBreathe());
      expect(IconAnimations.introFor('a'), isNull);
      expect(IconAnimations.introFor('b'), const IconTrimDraw());
      expect(IconAnimations.planFor('b').headLead, 3);
      expect(IconAnimations.of('c'), const IconAnimationProfile());
      IconAnimations.fallback = calm;
      expect(IconAnimations.of('c'), calm);
      IconAnimations.reset();
      expect(IconAnimations.has('a'), isFalse);
    });

    test('a profile can be changed one thing at a time', () {
      expect(busy.copyWith(), busy);
      expect(busy.copyWith().hashCode, busy.hashCode);
      final quiet = busy.copyWith(idle: const IconBreathe());
      expect(quiet, isNot(busy));
      expect((quiet.intro, quiet.idle), (busy.intro, const IconBreathe()));
      expect(quiet.morphInto, busy.morphInto);
    });
  });

  group('IconicBlurSwap', () {
    Widget swap(String icon, {VoidCallback? onEnd, bool reduced = false}) =>
        host(
          IconicBlurSwap(icon, duration: ms200, onEnd: onEnd),
          reduced: reduced,
        );

    testWidgets('asked for calm half way, it is over at once', (tester) async {
      var ends = 0;
      void onEnd() => ends++;
      await tester.pumpWidget(swap(Icons.menu, onEnd: onEnd));
      await tester.pumpWidget(swap(Icons.close, onEnd: onEnd));
      await tester.pump();
      await tester.pump(ms100);
      await tester.pumpWidget(swap(Icons.close, onEnd: onEnd, reduced: true));
      await tester.pump();
      final ink = await inkOf(tester, painter(tester));
      final close = await inkOf(tester, _stillPainter(Icons.close));
      expect(ink.differenceFrom(close), lessThan(0.002));
      await tester.pump(ms200);
      expect(ends, 1);
      await tester.pump(ms200);
      expect(ends, 1);
    });

    testWidgets('interrupted, it goes on from exactly what is on screen', (
      tester,
    ) async {
      var ends = 0;
      await tester.pumpWidget(swap(Icons.menu, onEnd: () => ends++));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(swap(Icons.close, onEnd: () => ends++));
      await tester.pump();
      await tester.pump(ms100);
      final before = await inkOf(tester, painter(tester));
      await tester.pumpWidget(swap(Icons.heart, onEnd: () => ends++));
      final after = await inkOf(tester, painter(tester));
      expect(after.differenceFrom(before), lessThan(0.02));
      await tester.pumpAndSettle();
      expect(ends, 1, reason: 'the swap cut short did not end');
      final end = await inkOf(tester, painter(tester));
      final heart = await inkOf(tester, still(IconGeometry.parse(Icons.heart)));
      expect(end.differenceFrom(heart), 0);
    });

    testWidgets('a slow icon keeps the old one crisp until it comes', (
      tester,
    ) async {
      final gate = Gate();
      await tester.pumpWidget(swap(Icons.menu));
      await tester.pumpWidget(swap('slow'));
      await tester.pump(ms200);
      final waiting = await inkOf(tester, painter(tester));
      final menu = await inkOf(tester, still(IconGeometry.parse(Icons.menu)));
      expect(waiting.differenceFrom(menu), 0);
      gate.open('slow');
      await tester.pumpAndSettle();
      final end = await inkOf(tester, painter(tester));
      expect(end.differenceFrom(menu), greaterThan(0.3));
    });

    testWidgets('a new version of the same icon is not a swap', (tester) async {
      var ends = 0;
      await tester.pumpWidget(swap(Icons.menu, onEnd: () => ends++));
      tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(ends, 0);
    });

    testWidgets('under reduced motion the new icon is just there', (
      tester,
    ) async {
      var ends = 0;
      const beat = IconMotion.iconSwap;
      await tester.pumpWidget(swap(Icons.menu, reduced: true));
      await tester.pumpWidget(
        swap(Icons.close, reduced: true, onEnd: () => ends++),
      );
      final now = await inkOf(tester, painter(tester));
      final close = await inkOf(tester, still(IconGeometry.parse(Icons.close)));
      expect(now.differenceFrom(close), 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(beat ~/ 2);
      expect(ends, 0);
      await tester.pump(beat);
      expect(ends, 1);
    });
  });
}
