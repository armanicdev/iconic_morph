import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';
import 'support/stage.dart';

const IconEffect _erase = IconTrimDraw(
  duration: Duration(seconds: 1),
  reversed: true,
);

/// What the widgets make of several things happening at once: an icon that is
/// slow to load, or not there at all, while the colour around it changes, or it
/// is told to play, or to stop, or to turn round.
void main() {
  const plan = IconMorphPlan(duration: ms200);
  const spin = IconSpin3D(duration: ms200);
  const spinning = IconSpin3D(loops: true);
  const red = Color(0xFFCC0000);

  late IconicAnimatedIconController remote;
  late int ends;
  setUp(() {
    remote = IconicAnimatedIconController();
    ends = 0;
  });
  tearDown(() {
    remote.dispose();
    cleanUp();
  });

  /// One of everything that plays, going from [a] to [b] where it can, and
  /// otherwise showing [b].
  final all = <String, Widget Function(String a, String b, {bool autoplay})>{
    'IconicAnimatedIcon':
        (a, b, {autoplay = true}) => IconicAnimatedIcon(
          b,
          effect: spin,
          autoplay: autoplay,
          controller: remote,
          onEnd: () => ends++,
        ),
    'IconicMorph':
        (a, b, {autoplay = true}) => IconicMorph(
          a,
          b,
          plan: plan,
          autoplay: autoplay,
          controller: remote,
          onEnd: () => ends++,
        ),
    'IconicShapeMorph':
        (a, b, {autoplay = true}) => IconicShapeMorph(
          a,
          b,
          duration: ms200,
          autoplay: autoplay,
          controller: remote,
          onEnd: () => ends++,
        ),
  };

  /// Everything the clock of the icon on screen does over [time].
  Future<List<double>> film(WidgetTester tester, Duration time) async {
    final seen = <double>[progress(tester)];
    for (var i = 0; i * 16 < time.inMilliseconds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      seen.add(progress(tester));
    }
    return seen;
  }

  all.forEach((name, build) {
    group(name, () {
      testWidgets('waits for a new icon without playing the old one again, '
          'whatever changes around it', (tester) async {
        final gate = Gate();
        await tester.pumpWidget(host(build(Icons.menu, Icons.close)));
        await tester.pumpAndSettle();
        expect((progress(tester), ends), (1, 1));
        await tester.pumpWidget(host(build(Icons.close, 'slow'), color: red));
        expect((await film(tester, ms200 * 2)).toSet(), {1.0});
        expect(ends, 1);
        gate.open('slow');
        await tester.pump();
        await tester.pump();
        expect(
          await film(tester, ms200 * 2),
          contains(inExclusiveRange(0, 1)),
          reason: 'the one that has come does play',
        );
        expect((progress(tester), ends), (1, 2));
      });

      testWidgets('plays when told to do so by itself after all', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(build(Icons.menu, Icons.close, autoplay: false)),
        );
        expect(progress(tester), 0);
        await tester.pumpWidget(host(build(Icons.menu, Icons.close)));
        await tester.pumpAndSettle();
        expect((progress(tester), ends), (1, 1));
        // And no more than once.
        await tester.pumpWidget(
          host(build(Icons.menu, Icons.close, autoplay: false)),
        );
        expect(tester.binding.hasScheduledFrame, isFalse);
      });

      testWidgets('says that it has ended where there is nothing to see', (
        tester,
      ) async {
        Gate().open('slow broken');
        await tester.pumpWidget(
          host(build(Icons.menu, 'slow broken', autoplay: false)),
        );
        await tester.pump(ms100);
        expect(tester.takeException(), isStateError);
        remote.play();
        await tester.pump(ms100);
        tester.takeException(); // the stand-in for a morph says so once more
        await tester.pump();
        expect((ends, isBlank(tester)), (0, true));
        await tester.pump(ms100);
        expect(ends, 1);
        // Told off in the meantime, it does not.
        remote.play();
        await tester.pump(ms100);
        remote.stop();
        await tester.pump(ms200);
        expect(ends, 1);
        // And none of that is kept for an icon that can be seen.
        remote.play();
        await tester.pumpWidget(
          host(build(Icons.close, Icons.menu, autoplay: false)),
        );
        await tester.pump(ms200 * 2);
        expect((progress(tester), ends), (0, 1));
      });
    });
  });

  group('an icon that is not there', () {
    final shows = <String, Widget Function(String icon)>{
      'IconImage': IconImage.asset,
      'IconicAnimatedIcon': (i) => IconicAnimatedIcon(i, effect: spin),
      'IconicBlurSwap': (i) => IconicBlurSwap(i, onEnd: () => ends++),
      'IconicMorph.toggle':
          (i) => IconicMorph.toggle(
            off: Icons.menu,
            on: 'slow broken',
            isOn: i != Icons.menu,
          ),
      'IconicShapeMorph.toggle':
          (i) => IconicShapeMorph.toggle(
            off: Icons.menu,
            on: 'slow broken',
            isOn: i != Icons.menu,
          ),
    };
    shows.forEach((name, build) {
      testWidgets('leaves $name blank, rather than on the one before', (
        tester,
      ) async {
        Gate().open('slow broken');
        final errors = <Object>[];
        final onError = FlutterError.onError;
        FlutterError.onError = (details) => errors.add(details.exception);
        try {
          await tester.pumpWidget(host(build(Icons.menu)));
          await tester.pump();
          expect(await offFrom(tester, Icons.menu), 0);
          await tester.pumpWidget(host(build('slow broken')));
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          if (!isBlank(tester)) {
            expect((await inkOf(tester, painter(tester))).amount, 0);
          }
          await tester.pumpWidget(host(build(Icons.menu)));
          await tester.pump();
          await tester.pumpAndSettle();
        } finally {
          FlutterError.onError = onError;
        }
        expect(errors, everyElement(isStateError));
        expect(errors, isNotEmpty);
        expect(await offFrom(tester, Icons.menu), 0);
        if (name == 'IconicBlurSwap') expect(ends, 2);
      });
    });
  });

  group('IconicAnimatedIcon', () {
    Widget icon(
      String icon,
      IconEffect effect, {
      bool autoplay = true,
      bool reduced = false,
      double timeScale = 1,
    }) => host(
      IconicAnimatedIcon(
        icon,
        effect: effect,
        autoplay: autoplay,
        timeScale: timeScale,
        controller: remote,
        onEnd: () => ends++,
      ),
      reduced: reduced,
    );

    const oneShots = <IconEffect>[
      IconSpin3D(),
      IconSpin3D.unlock(),
      IconSpin3D.flipIn(),
      IconTrimDraw(),
      IconTrace(),
      IconConverge(),
      IconWeightPulse(),
      IconDetailSpin(),
      IconGridPop(),
      IconLineShrink(),
      IconShuffle(),
      IconInboxRiffle(),
      IconLockEngage(),
      IconSequence([
        IconStep(IconSpin3D(), start: 0, end: 0.5),
        IconStep(IconWeightPulse(), start: 0.5, end: 1),
      ], duration: ms200),
    ];
    testWidgets('has nothing to bring back once a play is over', (
      tester,
    ) async {
      for (final effect in oneShots) {
        await tester.pumpWidget(
          icon(Icons.primitives, effect, autoplay: false),
        );
        remote.play();
        await tester.pumpAndSettle();
        remote.stop(); // the mouse has left it, say
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 10));
          expect(
            await offFrom(tester, Icons.primitives),
            lessThan(0.01),
            reason: '$effect',
          );
        }
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('stopped, it takes the shorter way back to itself', (
      tester,
    ) async {
      for (final (effect, at, goesOn) in const [
        (IconSpin3D(duration: Duration(seconds: 1)), 200, false),
        (IconSpin3D(duration: Duration(seconds: 1)), 800, true),
        // Whole at the start, and nothing at all at the end or after it.
        (_erase, 800, false),
        (_erase, 1200, false),
      ]) {
        await tester.pumpWidget(icon(Icons.primitives, effect));
        await tester.pump();
        await tester.pump(Duration(milliseconds: at));
        final before = progress(tester);
        remote.stop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(
          progress(tester),
          goesOn ? greaterThan(before) : lessThan(before),
          reason: '$effect at $at ms',
        );
        await tester.pumpAndSettle();
        expect(progress(tester), effect.restValue);
        expect(await offFrom(tester, Icons.primitives), 0);
        expect(ends, at < 1000 ? 0 : 1);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('brings a loop to rest before it does something else', (
      tester,
    ) async {
      final key = GlobalKey();
      Widget build(IconEffect effect) =>
          RepaintBoundary(key: key, child: icon(Icons.primitives, effect));
      await tester.pumpWidget(build(spinning));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280)); // well turned away
      final before = await screenOf(tester, key);
      await tester.pumpWidget(build(const IconWeightPulse()));
      expect((await screenOf(tester, key)).differenceFrom(before), 0);
      final seen = <double>[];
      while (painter<IconEffectPainter>(tester).effect == spinning) {
        seen.add(progress(tester));
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(seen, [...seen]..sort((a, b) => b.compareTo(a)));
      expect(seen.last, lessThan(0.01));
      expect(painter<IconEffectPainter>(tester).effect, isA<IconWeightPulse>());
      await tester.pumpAndSettle();
      expect(ends, 1);
    });

    testWidgets('goes on at its new speed in the direction it was going', (
      tester,
    ) async {
      Widget build(double timeScale) =>
          icon(Icons.menu, const IconBreathe(), timeScale: timeScale);
      await tester.pumpWidget(build(1));
      await tester.pump();
      await tester.pump(const IconBreathe().duration * 1.5); // half way out
      final before = progress(tester);
      await tester.pumpWidget(build(2));
      await tester.pump();
      final out = await film(tester, const IconBreathe().duration * 0.9);
      expect(out.first, before);
      expect(out.last, closeTo(before - 0.45, 0.02), reason: 'half as fast');
      final on = await film(tester, const IconBreathe().duration * 0.2);
      expect(on.last, closeTo(0.05, 0.02), reason: 'and in again');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is stopped, and calmed, with the next icon still to come', (
      tester,
    ) async {
      Gate();
      for (final stop in <Future<void> Function()>[
        () async => remote.stop(),
        () => tester.pumpWidget(icon('slow', spinning, reduced: true)),
      ]) {
        await tester.pumpWidget(icon(Icons.menu, spinning));
        await tester.pump(ms100);
        await tester.pumpWidget(icon('slow', spinning));
        await tester.pump(ms100);
        expect(tester.binding.hasScheduledFrame, isTrue);
        await stop();
        await tester.pump();
        await tester.pump(ms200);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(await offFrom(tester, Icons.menu), 0);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('an effect that takes over from a loop plays, and ends', (
      tester,
    ) async {
      for (final reduced in const [false, true]) {
        ends = 0;
        Widget build(IconEffect effect) =>
            icon(Icons.menu, effect, autoplay: false, reduced: reduced);
        await tester.pumpWidget(build(spinning));
        remote.play(); // busy…
        await tester.pump(ms100);
        await tester.pumpWidget(build(const IconTrimDraw())); // …and done
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect((progress(tester), ends), (1, 1), reason: 'reduced: $reduced');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('a morph takes up a new plan for the icons it has', (
    tester,
  ) async {
    const other = IconMorphPlan(duration: ms100, headLead: 3);
    await tester.pumpWidget(
      host(const IconicMorph(Icons.menu, Icons.close, plan: plan)),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      host(const IconicMorph(Icons.menu, Icons.close, plan: other)),
    );
    // It is there already, and has only to know for the way back.
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(painter<IconicMorphPainter>(tester).plan, other);
    await tester.pumpWidget(
      host(
        const IconicMorph(Icons.menu, Icons.close, plan: other, reverse: true),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(progress(tester), closeTo(0.5, 0.01));
    await tester.pumpAndSettle();

    const spec = ShapeMorphSpec(curve: Curves.linear);
    await tester.pumpWidget(
      host(const IconicShapeMorph(Icons.menu, Icons.close, scrub: 0.5)),
    );
    await tester.pumpWidget(
      host(
        const IconicShapeMorph(Icons.menu, Icons.close, scrub: 0.5, spec: spec),
      ),
    );
    expect(painter<ShapeMorphPainter>(tester).spec, spec);
  });

  group('a morph that goes both ways', () {
    final morphs = <String, Widget Function({required bool open, double? at})>{
      'IconicMorph':
          ({required open, at}) => IconicMorph(
            Icons.menu,
            Icons.close,
            plan: plan,
            reverse: !open,
            scrub: at,
            controller: remote,
            onEnd: () => ends++,
          ),
      'IconicShapeMorph':
          ({required open, at}) => IconicShapeMorph(
            Icons.menu,
            Icons.close,
            duration: ms200,
            reverse: !open,
            scrub: at,
            controller: remote,
            onEnd: () => ends++,
          ),
    };
    morphs.forEach((name, build) {
      testWidgets('dragged all the way and let go, $name ends once', (
        tester,
      ) async {
        for (final (from, to) in const [(0.0, 1.0), (0.0, 0.7), (1.0, 0.0)]) {
          await tester.pumpWidget(host(build(open: from == 1)));
          await tester.pumpAndSettle();
          expect(progress(tester), from);
          ends = 0;
          for (var i = 1; i <= 5; i++) {
            final at = from + (to - from) * i / 5;
            await tester.pumpWidget(host(build(open: from == 1, at: at)));
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(ends, 0);
          await tester.pumpWidget(host(build(open: to > 0.5)));
          await tester.pumpAndSettle();
          expect((progress(tester), ends), (to > 0.5 ? 1 : 0, 1));
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('told to turn round and to play in one breath, $name sets '
          'off from the icon on screen', (tester) async {
        await tester.pumpWidget(host(build(open: true)));
        await tester.pumpAndSettle();
        expect((progress(tester), ends), (1, 1));
        for (final playFirst in const [false, true]) {
          final open = playFirst;
          if (playFirst) remote.play();
          await tester.pumpWidget(host(build(open: open)));
          if (!playFirst) remote.play();
          await tester.pump();
          final seen = await film(tester, ms200 + ms100);
          expect(seen.first, open ? 0 : 1);
          expect(seen, contains(inExclusiveRange(0, 1)));
          expect(seen.last, open ? 1 : 0);
        }
        expect(ends, 3);
      });

      testWidgets('turned round as motion comes back, $name ends once', (
        tester,
      ) async {
        await tester.pumpWidget(host(build(open: true), reduced: true));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpWidget(host(build(open: true)));
        await tester.pumpWidget(host(build(open: false)));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect((progress(tester), ends), (0, 1));
      });
    });
  });

  group('IconicMorphHero', () {
    late int settled;
    setUp(() => settled = 0);
    const action = Still(id: 7);

    Widget hero(
      String icon, {
      IconEffect? intro,
      IconEffect? idle,
      bool reduced = false,
      bool reverse = false,
      IconMorphPlan plan = plan,
      Widget? Function(String)? restBuilder,
      IconEffect? Function(String)? idleBuilder,
    }) => host(
      IconicMorphHero(
        icon,
        plan: plan,
        reverse: reverse,
        intro: intro,
        idle: idle,
        idleBuilder: idleBuilder,
        restBuilder: restBuilder,
        actionEffect: action,
        actionController: remote,
        semanticLabel: 'Hero',
        onSettled: () => settled++,
      ),
      reduced: reduced,
    );

    /// Long enough for anything under way to be over.
    Future<void> rest(WidgetTester tester) async {
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('settles on a stop along the way that will do after all', (
      tester,
    ) async {
      final gate = Gate();
      for (final reduced in const [false, true]) {
        settled = 0;
        await tester.pumpWidget(hero(Icons.menu, reduced: reduced));
        await rest(tester);
        expect(settled, 1);
        await tester.pumpWidget(hero(Icons.close, reduced: reduced));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpWidget(hero('slow', reduced: reduced));
        remote.play(); // for when it has come to rest
        await rest(tester);
        expect(settled, 1, reason: 'the cross is not what it was asked for');
        expect(await offFrom(tester, Icons.close), 0);
        await tester.pumpWidget(hero(Icons.close, reduced: reduced));
        await rest(tester);
        expect(settled, 2);
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.pumpWidget(const SizedBox());
      }
      gate.open('slow');
    });

    testWidgets('an entrance cut short by a change taken back is over', (
      tester,
    ) async {
      const intro = IconTrimDraw();
      Gate();
      for (final other in [Icons.close, 'slow']) {
        settled = 0;
        await tester.pumpWidget(hero(Icons.menu, intro: intro));
        await tester.pump();
        await tester.pump(ms200);
        await tester.pumpWidget(hero(other, intro: intro));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpWidget(hero(Icons.menu, intro: intro));
        await rest(tester);
        expect(settled, 1);
        expect(await offFrom(tester, Icons.menu), 0);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('landing in the frame that asks for more is no rest', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu));
      await rest(tester);
      await tester.pumpWidget(hero(Icons.close));
      await tester.pump();
      await tester.pump(ms100);
      await tester.pumpWidget(
        hero(Icons.heart),
        duration: const Duration(milliseconds: 101),
      );
      expect(painter<CustomPainter>(tester), isA<IconicMorphPainter>());
      expect(settled, 1);
      await rest(tester);
      expect(settled, 2);
    });

    testWidgets('an action called off before it began is not played', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu, idle: const IconBreathe()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      remote.play(); // the breath has to be let out first
      await tester.pump(const Duration(milliseconds: 20));
      remote.stop();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        final now = painter<CustomPainter>(tester);
        expect(now is IconEffectPainter && now.effect == action, isFalse);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('reads its plan when its icon changes, and not after', (
      tester,
    ) async {
      final gate = Gate();
      const first = IconMorphPlan(duration: ms200, headLead: 2);
      const other = IconMorphPlan(duration: ms200, headLead: 3);
      await tester.pumpWidget(hero(Icons.menu, plan: first));
      await tester.pumpAndSettle();
      await tester.pumpWidget(hero('slow', plan: other, reverse: true));
      await tester.pumpWidget(hero('slow', plan: first)); // still loading
      gate.open('slow');
      await tester.pump();
      await tester.pump();
      final flight = painter<IconicMorphPainter>(tester);
      expect((flight.plan, flight.reverse), (other, true));
      await tester.pumpAndSettle();
    });

    testWidgets('asks its builders while it is being built, and only then', (
      tester,
    ) async {
      // What listens to something around it may do so in a build alone.
      final outside = <String>[];
      void check(String who) {
        if (!tester.binding.buildOwner!.debugBuilding) outside.add(who);
      }

      Widget build(String icon) => hero(
        icon,
        idleBuilder: (_) {
          check('idleBuilder');
          return const IconBreathe();
        },
        restBuilder: (icon) {
          check('restBuilder');
          return icon == Icons.close
              ? const SizedBox(key: ValueKey('mine'))
              : null;
        },
      );
      await tester.pumpWidget(build(Icons.menu));
      await tester.pump();
      expect(painter<IconEffectPainter>(tester).effect, const IconBreathe());
      await tester.pumpWidget(build(Icons.close));
      await rest(tester);
      expect(find.byKey(const ValueKey('mine')), findsOneWidget);
      expect(outside, isEmpty);
      expect(settled, 2);
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel('Hero'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('lands on the version of an icon that hot reload brings', (
      tester,
    ) async {
      var width = 4;
      IconGeometry.resolver =
          (icon) async =>
              icon == 'edited'
                  ? (viewBox: 24.0, isFill: false, pathData: ['M4 12h$width'])
                  : null;
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpAndSettle();
      await tester.pumpWidget(hero('edited'));
      await tester.pump();
      await tester.pump(ms100);
      expect(painter<CustomPainter>(tester), isA<IconicMorphPainter>());
      width = 16;
      tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
      await tester.pump();
      await tester.pumpAndSettle();
      final ink = await inkOf(tester, painter(tester));
      expect(ink.bounds.width / 4, closeTo(18, 0.5)); // cap to cap
      expect(settled, 2);
    });
  });

  group('IconicMorphSequence', () {
    const dwell = Duration(milliseconds: 300);
    Widget sequence(List<String> icons, {IconEffect? intro}) => host(
      IconicMorphSequence(
        icons,
        dwell: dwell,
        intro: intro,
        planFor: (_) => plan,
      ),
    );

    String asked(WidgetTester tester) =>
        tester.widget<IconicMorphHero>(find.byType(IconicMorphHero)).icon;

    /// The icons asked for over the next three seconds, one after the other.
    Future<List<String>> watch(WidgetTester tester) async {
      final seen = <String>[asked(tester)];
      for (var i = 0; i < 150; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (asked(tester) != seen.last) seen.add(asked(tester));
      }
      return seen;
    }

    testWidgets('goes on from a new list whose first icon is not there', (
      tester,
    ) async {
      Gate().open('slow broken');
      await tester.pumpWidget(sequence(const [Icons.menu, Icons.close]));
      await tester.pump(ms100);
      await tester.pumpWidget(
        sequence(const ['slow broken', Icons.ring, Icons.heart]),
      );
      final seen = await watch(tester);
      expect(tester.takeException(), isStateError);
      expect(seen.take(4), [
        'slow broken',
        Icons.ring,
        Icons.heart,
        Icons.ring,
      ]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('goes on from a list taken back before it was shown', (
      tester,
    ) async {
      Gate();
      await tester.pumpWidget(sequence(const [Icons.menu, Icons.close]));
      await tester.pump(ms100);
      await tester.pumpWidget(sequence(const ['slow', Icons.heart]));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpWidget(sequence(const [Icons.menu, Icons.close]));
      expect(await watch(tester), contains(Icons.close));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('goes on after a hot reload, whatever it was doing', (
      tester,
    ) async {
      for (final ms in const [100, 750, 850, 1000]) {
        await tester.pumpWidget(
          sequence(const [
            Icons.menu,
            Icons.close,
          ], intro: IconTrimDraw(duration: ms200 * 2)),
        );
        await tester.pump();
        await tester.pump(Duration(milliseconds: ms));
        tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
        final seen = await watch(tester);
        expect(seen, containsAll([Icons.menu, Icons.close]), reason: '$ms ms');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
