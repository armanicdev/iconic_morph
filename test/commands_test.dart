import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';
import 'support/stage.dart';

/// What the widgets make of a command that comes along with something else.
///
/// Every button does it: `setState(() => …); controller.play();`. The widget hears
/// of the command at once, and of what it was given with it only as it is built.
void main() {
  const plan = IconMorphPlan(duration: ms200);
  const frame = Duration(milliseconds: 16);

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

  group('told in one breath with setState,', () {
    final players = <String, Widget Function(String icon, {bool autoplay})>{
      'IconicAnimatedIcon':
          (icon, {autoplay = false}) => IconicAnimatedIcon(
            icon,
            effect: const IconSpin3D(duration: ms200),
            autoplay: autoplay,
            controller: remote,
            onEnd: () => ends++,
          ),
      'IconicMorph':
          (icon, {autoplay = false}) => IconicMorph(
            Icons.menu,
            icon,
            plan: plan,
            autoplay: autoplay,
            controller: remote,
            onEnd: () => ends++,
          ),
      'IconicShapeMorph':
          (icon, {autoplay = false}) => IconicShapeMorph(
            Icons.menu,
            icon,
            duration: ms200,
            autoplay: autoplay,
            controller: remote,
            onEnd: () => ends++,
          ),
    };
    players.forEach((name, build) {
      testWidgets('$name plays its new icon', (tester) async {
        await tester.pumpWidget(host(build(Icons.close)));
        remote.play();
        await tester.pumpWidget(host(build(Icons.heart)));
        await tester.pump(ms100);
        await tester.pump(ms200);
        expect((progress(tester), ends), (1, 1));
        // And that is over with the frame.
        remote.play();
        await tester.pumpAndSettle();
        await tester.pumpWidget(host(build(Icons.close)));
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect((progress(tester), ends), (0, 2));
      });

      testWidgets('$name leaves its new icon be', (tester) async {
        await tester.pumpWidget(host(build(Icons.close, autoplay: true)));
        await tester.pump();
        await tester.pump(ms100);
        remote.stop();
        await tester.pumpWidget(host(build(Icons.heart, autoplay: true)));
        await tester.pumpAndSettle();
        expect((progress(tester), ends), (0, 0));
        // The one after that comes without a command.
        await tester.pumpWidget(host(build(Icons.close, autoplay: true)));
        await tester.pumpAndSettle();
        expect((progress(tester), ends), (1, 1));
      });
    });

    testWidgets('a spinner that is done stops', (tester) async {
      Widget spinner(String icon) => host(
        IconicAnimatedIcon(
          icon,
          effect: const IconSpin3D(loops: true),
          controller: remote,
        ),
      );
      await tester.pumpWidget(spinner(Icons.ring));
      await tester.pump(ms100);
      remote.stop();
      await tester.pumpWidget(spinner(Icons.heart));
      await tester.pumpAndSettle(); // or it would never come to that
      expect(await offFrom(tester, Icons.heart), 0);
    });

    testWidgets('a new effect plays without the icon vanishing first', (
      tester,
    ) async {
      Widget icon(IconEffect effect) => host(
        IconicAnimatedIcon(Icons.menu, effect: effect, controller: remote),
      );
      await tester.pumpWidget(icon(const IconTrimDraw()));
      await tester.pumpAndSettle();
      final whole = (await inkOf(tester, painter(tester))).amount;
      remote.play(); // which would draw it on again
      await tester.pumpWidget(icon(const IconWeightPulse()));
      for (var i = 0; i < 10; i++) {
        final now = (await inkOf(tester, painter(tester))).amount;
        expect(now / whole, greaterThan(0.95), reason: 'frame $i');
        await tester.pump(frame);
      }
      await tester.pumpAndSettle();
    });

    testWidgets('a new speed is the speed it plays at', (tester) async {
      final byName = <String, Widget Function(int slower)>{
        'IconicAnimatedIcon':
            (slower) => IconicAnimatedIcon(
              Icons.menu,
              effect: const IconSpin3D(duration: ms200),
              timeScale: slower.toDouble(),
              autoplay: false,
              controller: remote,
            ),
        'IconicMorph':
            (slower) => IconicMorph(
              Icons.menu,
              Icons.close,
              plan: IconMorphPlan(duration: ms200 * slower),
              autoplay: false,
              controller: remote,
            ),
        'IconicShapeMorph':
            (slower) => IconicShapeMorph(
              Icons.menu,
              Icons.close,
              duration: ms200 * slower,
              autoplay: false,
              controller: remote,
            ),
      };
      for (final MapEntry(key: name, value: build) in byName.entries) {
        await tester.pumpWidget(host(build(1)));
        remote.play();
        await tester.pumpWidget(host(build(4))); // in slow motion, please
        await tester.pump();
        await tester.pump(ms200);
        expect(progress(tester), closeTo(0.25, 0.01), reason: name);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('let go of, a morph plays, or does not', (tester) async {
      Widget morph(double? at, {required bool autoplay}) => host(
        IconicMorph(
          Icons.menu,
          Icons.close,
          plan: plan,
          scrub: at,
          autoplay: autoplay,
          controller: remote,
          onEnd: () => ends++,
        ),
      );
      await tester.pumpWidget(morph(0.7, autoplay: false));
      remote.play();
      await tester.pumpWidget(morph(null, autoplay: false));
      expect(progress(tester), 0);
      await tester.pumpAndSettle();
      expect((progress(tester), ends), (1, 1));

      await tester.pumpWidget(morph(0.7, autoplay: true));
      remote.stop();
      await tester.pumpWidget(morph(null, autoplay: true));
      expect(progress(tester), 0.7);
      await tester.pumpAndSettle();
      expect((progress(tester), ends), (0, 1));
    });

    testWidgets('turned round, a morph stays where it now waits', (
      tester,
    ) async {
      Widget morph({required bool reverse}) => host(
        IconicMorph(
          Icons.menu,
          Icons.close,
          plan: plan,
          reverse: reverse,
          controller: remote,
          onEnd: () => ends++,
        ),
      );
      await tester.pumpWidget(morph(reverse: false));
      await tester.pumpAndSettle();
      expect((progress(tester), ends), (1, 1));
      remote.stop();
      await tester.pumpWidget(morph(reverse: true));
      await tester.pumpAndSettle();
      expect((progress(tester), ends), (1, 1));
    });
  });

  group('told in one breath with being put on screen,', () {
    // A tick in place of a label, or another icon under another key.
    Map<String, Widget Function({required bool autoplay})> widgets() => {
      'IconicAnimatedIcon':
          ({required autoplay}) => IconicAnimatedIcon(
            Icons.close,
            effect: const IconTrimDraw(duration: ms200),
            autoplay: autoplay,
            controller: remote,
            onEnd: () => ends++,
          ),
      'IconicMorph':
          ({required autoplay}) => IconicMorph(
            Icons.menu,
            Icons.close,
            plan: plan,
            autoplay: autoplay,
            controller: remote,
            onEnd: () => ends++,
          ),
    };
    for (final name in ['IconicAnimatedIcon', 'IconicMorph']) {
      testWidgets('$name plays, or does not', (tester) async {
        remote.play();
        await tester.pumpWidget(host(widgets()[name]!(autoplay: false)));
        await tester.pumpAndSettle();
        expect(ends, 1);
        await tester.pumpWidget(const SizedBox());
        remote.stop();
        await tester.pumpWidget(host(widgets()[name]!(autoplay: true)));
        await tester.pumpAndSettle();
        expect(ends, 1);
        // What was said before that is of no interest any more.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(host(widgets()[name]!(autoplay: true)));
        await tester.pumpAndSettle();
        expect(ends, 2);
      });
    }

    testWidgets('a hero reacts once it is there', (tester) async {
      final seen = <IconEffect>{};
      remote.play();
      await tester.pumpWidget(
        host(
          IconicMorphHero(
            Icons.menu,
            intro: const Still(),
            actionEffect: const Still(id: 1),
            actionController: remote,
          ),
        ),
      );
      for (var i = 0; i < 40; i++) {
        final now = painter<CustomPainter>(tester);
        if (now is IconEffectPainter) seen.add(now.effect);
        await tester.pump(frame);
      }
      expect(seen, {const Still(), const Still(id: 1)});
    });
  });

  testWidgets('a command from a remote control it has only just been given '
      'counts', (tester) async {
    final other = IconicAnimatedIconController();
    addTearDown(other.dispose);
    Widget icon(
      IconicAnimatedIconController remote, {
      String icon = Icons.menu,
    }) => host(
      IconicAnimatedIcon(
        icon,
        effect: const IconSpin3D(duration: ms200),
        autoplay: false,
        controller: remote,
        onEnd: () => ends++,
      ),
    );
    await tester.pumpWidget(icon(remote));
    other.play();
    await tester.pumpWidget(icon(other));
    await tester.pumpAndSettle();
    expect(ends, 1);
    remote.play(); // which it does not listen to any more
    await tester.pump();
    await tester.pumpWidget(icon(remote));
    await tester.pumpAndSettle();
    expect(ends, 1);
    // Nor does one that has nothing to say take back what the last one said.
    final gate = Gate();
    await tester.pumpWidget(icon(remote, icon: 'slow'));
    remote.play();
    await tester.pump();
    await tester.pumpWidget(icon(other, icon: 'slow 2'));
    gate.open('slow 2');
    await tester.pump();
    await tester.pumpAndSettle();
    expect(ends, 2);
    // To stop counts as well.
    other.play();
    await tester.pump(ms100);
    remote.stop();
    await tester.pumpWidget(icon(remote, icon: 'slow 2'));
    await tester.pumpAndSettle();
    expect(ends, 2);

    Widget hero(IconicAnimatedIconController remote) => host(
      IconicMorphHero(
        Icons.menu,
        actionEffect: const Still(),
        actionController: remote,
      ),
    );
    await tester.pumpWidget(hero(remote));
    other.play();
    await tester.pumpWidget(hero(other));
    await tester.pump();
    expect(painter<IconEffectPainter>(tester).effect, const Still());
    await tester.pumpAndSettle();
  });

  group('told in the frame in which it gets there,', () {
    // Two icons side by side, and the end of the one is what tells the other.
    Widget pair({
      required IconEffect first,
      required VoidCallback onEnd,
      required IconEffect second,
    }) => host(
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconicAnimatedIcon(Icons.menu, effect: first, onEnd: onEnd),
          IconicAnimatedIcon(
            Icons.close,
            effect: second,
            controller: remote,
            onEnd: () => ends++,
          ),
        ],
      ),
    );

    testWidgets('a blink stops for good', (tester) async {
      await tester.pumpWidget(
        pair(
          first: const Still(), // for as long as the lids move
          onEnd: remote.stop,
          second: const IconBlink(
            duration: Duration(seconds: 2),
            blinkFraction: 0.1,
          ),
        ),
      );
      await tester.pump(ms200 * 2);
      for (var i = 0; i < 300; i++) {
        await tester.pump(frame);
        expect(tester.binding.hasScheduledFrame, isFalse, reason: 'frame $i');
      }
    });

    testWidgets('an icon that was being stopped plays', (tester) async {
      const long = Duration(seconds: 2);
      await tester.pumpWidget(
        pair(
          first: const Still(duration: Duration(milliseconds: 300)),
          onEnd: remote.play,
          second: const IconSpin3D(duration: long),
        ),
      );
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.pump(frame);
      }
      remote.stop(); // which takes it 120 ms, and so until then
      for (var i = 0; i < 20; i++) {
        await tester.pump(frame);
      }
      await tester.pump(long);
      await tester.pump(frame);
      expect(ends, 1);
    });
  });

  group('IconicMorphHero', () {
    const action = IconWeightPulse(duration: ms200);
    const other = IconTrace(duration: ms200);

    Widget hero(String icon, {IconEffect? act = action, IconEffect? idle}) =>
        host(
          IconicMorphHero(
            icon,
            plan: plan,
            idle: idle,
            actionEffect: act,
            actionController: remote,
          ),
        );

    /// The effects that play over the next second, one after another, and whether
    /// on the menu.
    Future<List<(IconEffect, bool)>> plays(WidgetTester tester) async {
      final seen = <(IconEffect, bool)>[];
      for (var i = 0; i < 60; i++) {
        final now = painter<CustomPainter>(tester);
        // At rest it may well be there without having begun.
        if (now is IconEffectPainter && now.progress.value > 0) {
          final isMenu = identical(now.geom, IconGeometry.peek(Icons.menu));
          final what = (now.effect, isMenu);
          if (seen.isEmpty || seen.last != what) seen.add(what);
        }
        await tester.pump(frame);
      }
      return seen;
    }

    testWidgets('reacts on the icon it was given with the command', (
      tester,
    ) async {
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpAndSettle();
      remote.play();
      await tester.pumpWidget(hero(Icons.close));
      expect(await plays(tester), [(action, false)]);
    });

    testWidgets('reacts with the effect it was given with the command', (
      tester,
    ) async {
      for (final before in const [null, action]) {
        await tester.pumpWidget(hero(Icons.menu, act: before));
        await tester.pumpAndSettle();
        remote.play();
        await tester.pumpWidget(hero(Icons.menu, act: other));
        expect(await plays(tester), [(other, true)], reason: 'it had $before');
        // Just as it does if there is a breath to be let out first.
        await tester.pumpWidget(
          hero(Icons.menu, act: before, idle: const Still(loops: true)),
        );
        await tester.pump(ms100);
        await tester.pump(ms100);
        remote.play();
        await tester.pumpWidget(hero(Icons.menu, act: other));
        expect((await plays(tester)).last, (other, true));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('keeps an action for the icon that is still loading', (
      tester,
    ) async {
      final gate = Gate();
      await tester.pumpWidget(hero(Icons.menu));
      await tester.pumpAndSettle();
      await tester.pumpWidget(hero('slow'));
      remote.play();
      expect(await plays(tester), isEmpty);
      gate.open('slow');
      expect(await plays(tester), [(action, false)]);
    });

    testWidgets('keeps none for the next where the icon is not there', (
      tester,
    ) async {
      for (final isKnown in const [false, true]) {
        final gate = Gate();
        await tester.pumpWidget(hero('slow broken'));
        if (!isKnown) remote.play();
        gate.open('slow broken');
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isStateError);
        if (isKnown) remote.play();
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpWidget(hero(Icons.menu));
        expect(await plays(tester), isEmpty, reason: 'known: $isKnown');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
