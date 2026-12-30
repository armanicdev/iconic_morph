# iconic_morph

[![pub](https://img.shields.io/pub/v/iconic_morph.svg)](https://pub.dev/packages/iconic_morph)
[![CI](https://github.com/armanicdev/iconic_morph/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/armanicdev/iconic_morph/actions/workflows/ci.yml)

**Your SVG icons, moving.** Morph one into another, turn it in 3D, draw it on, or
keep it quietly alive.

![Five icons turning on and off: a menu becomes a cross, a heart fills in, a bell is crossed out, a play button splits into a pause, a sun becomes a moon](doc/media/states.webp)

- **Works with the icons you have.** Lucide, Tabler, Phosphor, Heroicons, Figma
  exports: outlined, filled or two-toned, on a grid of any size.
- **Drawn live from their curves.** No frames, no files to author, no blur at large
  sizes. A line keeps its weight even edge-on in a 3D turn.
- **Flutter and nothing else.** No Rive, no Lottie, no `flutter_svg`. Every
  platform, WebAssembly included.

> By [Armanic Studio](https://pub.dev/publishers/armanic.studio).

## Start here

```bash
flutter pub add iconic_morph
```

Give it the two icons and say which one you want:

```dart
import 'package:iconic_morph/iconic_morph.dart';

IconButton(
  onPressed: () => setState(() => liked = !liked),
  icon: IconicShapeMorph.toggle(
    off: 'assets/icons/heart.svg',
    on: 'assets/icons/heart_solid.svg',
    isOn: liked,
    colorEnd: Colors.pink,
  ),
)
```

What the two have in common stays where it is, an outline fills in, an arrow that
points another way turns, and the rest bends across. Tap again half way and it goes
back from there. Colour and size come from the button, as they would for an `Icon`.

Everywhere an icon is asked for you can give the path of an SVG asset, listed under
`flutter: assets:` in your `pubspec.yaml` like any other, or SVG markup itself. Three
icons come with the package (`MorphIcons`), so you can try it before you have any of
your own.

## Which one do I want?

| You have | Use |
| --- | --- |
| two states of one thing: outline and solid, menu and close, locked and open, bell and muted | `IconicShapeMorph.toggle` |
| icons with little in common, and a story to tell | `IconicMorphHero`, `IconicMorph` |
| two states that have nothing to do with each other: copy, copied | `IconicBlurSwap` |
| one icon that should do something | `IconicAnimatedIcon` |
| a list of icons to run through | `IconicMorphSequence` |
| an icon that just stands there | `IconImage` |

## One line travels

![A person, a face and a padlock turn into one another, as do a shield, a tick and a bell, and a heart, a house and a gear: each time one line of the old icon flies over and becomes part of the new one](doc/media/travel.webp)

A real line of the first icon lifts off, flies over and settles as a real line of
the next, while everything else undraws and draws itself around it. What the two have
in common stays where it is. Hand `IconicMorphHero` a different icon whenever you like:

```dart
IconicMorphHero(
  switch (stage) {
    Stage.account => 'assets/icons/user.svg',
    Stage.verify => 'assets/icons/face.svg',
    Stage.done => 'assets/icons/lock.svg',
  },
  size: 72,
)
```

It is one element that never gets rebuilt from scratch, so it can sit above the
pages of a flow and carry from each to the next. It can make an entrance
(`intro`), stay alive at rest (`idle`) and react without changing
(`actionEffect`).

Which line travels is chosen for you. When it matters, say so, with points on a
24-unit box:

```dart
// The shoulders become the smile.
IconicMorph(
  MorphIcons.user,
  MorphIcons.face,
  plan: const IconMorphPlan(heroAnchor: Offset(12, 16)),
)
```

## One icon, doing something

![Eighteen effects side by side](doc/media/effects.webp)

```dart
IconicAnimatedIcon('assets/icons/lock.svg', effect: const IconSpin3D.unlock())
```

| Effect | What it does |
| --- | --- |
| `IconSpin3D` | a turn in depth; also `.unlock()`, `.flipIn()` and `.idleTilt()` |
| `IconTrimDraw` | a pen draws it on, or erases it; or every line at once |
| `IconTrace` | a comet of light runs along its lines; also `.idle()` |
| `IconConverge` | its parts drift in and assemble |
| `IconWeightPulse` | its lines thicken and settle; also `.heartbeat()` |
| `IconBreathe`, `IconBlink` | keep it alive at rest |
| `IconDetailSpin`, `IconGridPop`, `IconLineShrink`, `IconShuffle`, `IconInboxRiffle`, `IconLockEngage` | answer a press, each made for a kind of icon |
| `IconSequence` | several of them, one after another |

Play them when you want with a controller, which works for the morphs too:

```dart
final lock = IconicAnimatedIconController();

IconicAnimatedIcon(
  'assets/icons/lock.svg',
  effect: const IconLockEngage(),
  controller: lock,
  autoplay: false,
  onEnd: () => print('locked'),
)

lock.play();
```

To follow a slider, a scroll or a drag instead, hold a morph at a point with
`scrub: 0.4`.

## Your icons

**What is understood.** Paths and every basic shape, groups and transforms,
attributes, inline styles and simple `<style>` rules, `<use>`, opacity, both fill
rules, and a line's own width, caps and joins. Any `viewBox`: icons are laid out on
a 24-unit grid, so a 16 px icon can become one from a 256 px set. Held against
Chromium's rendering of 10,000 icons from 18 popular sets, the median icon differs
by 0.2% of its ink, and 99.4% of them by less than a tenth.

**What is not.** An icon has one colour, the one you give it, at whatever opacity
its parts have. Masks, clip paths, dashes, text and images are ignored, and so is
the artboard a drawing tool may have left behind it.

**Loading.** Markup is ready on the first frame, and an asset from the second time
it is shown. To have assets ready the first time too:

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await IconGeometry.precache(['assets/icons/menu.svg', 'assets/icons/close.svg']);
  runApp(const MyApp());
}
```

**Baking.** In an app with many icons you can read them all once, at build time,
and ship one small file in place of the SVGs:

```bash
dart run iconic_morph:bake assets/icons assets/icons.json
```

List `assets/icons.json` in your `pubspec.yaml` where the folder of SVGs was, and
point the app to it:

```dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  IconGeometry.useManifest('assets/icons.json'); // before any icon paints
  runApp(const MyApp());
}
```

The names you give your widgets stay the same.

**From elsewhere.** SVGs can come from any `AssetBundle`. Flutter has one for the
network, though not for the web:

```dart
import 'package:flutter/services.dart';

IconGeometry.bundle = NetworkAssetBundle(Uri.parse('https://example.com/icons/'));
```

## Feel

Motion here is built on four curves, named for how they feel. Wherever there is a
`curve` to set, any `Curve` of yours will do.

| Curve | How it moves | What for |
| --- | --- | --- |
| `IconicEase.glide` | speeds up, slows down | calm, for a change nobody asked for just now |
| `IconicEase.arrive` | moving at once, then all settling | detail that answers a press |
| `IconicEase.flight` | leaves decisively, lands gently | how a line travels |
| `IconicEase.snap` | a spring with no overshoot | how a shape morphs, and how native controls move |

```dart
IconicMorph(a, b, plan: const IconMorphPlan(curve: IconicEase.snap))

// What becomes what can be a design decision too.
IconicShapeMorph(
  'assets/icons/face.svg',
  'assets/icons/face_alert.svg',
  spec: const ShapeMorphSpec(pairs: [
    (Offset(12, 10.5), Offset(12, 10)), // the nose becomes the stem of the "!"
    (Offset(12, 16), Offset(12, 16)), //   and the smile its dot
  ]),
  colorEnd: const Color(0xFFDC2626),
)
```

Lines never end on a dot. A round-capped stroke shorter than it is wide *is* a
dot, so anything that draws itself on or off fades while it is still a line.
`StrokeTaper` has the timing, for effects of your own.

When the system asks for reduced motion, every widget here goes straight to where
the motion would have ended. `onEnd` still comes when it would have.

## An effect of your own

```dart
import 'dart:math';

class IconWobble extends IconEffect with IconEffectEquality {
  const IconWobble({this.angle = 0.2});

  final double angle; // radians

  @override
  Duration get duration => const Duration(milliseconds: 500);

  @override
  List<Object?> get props => [angle];

  @override
  void paint(Canvas canvas, Size size, IconGeometry geom, double t, Paint paint) {
    for (final piece in geom.pieces) {
      final c = piece.centroid;
      canvas
        ..save()
        ..translate(c.dx, c.dy)
        ..rotate(angle * sin(t * pi * 4) * (1 - t))
        ..translate(-c.dx, -c.dy);
      piece.paint(canvas, paint);
      canvas.restore();
    }
  }
}
```

An icon comes apart into `pieces`: each line of an outline, each figure of a solid
one together with its holes. `contours` go further, down to the point and
direction at any distance along a curve. To paint with a clock of your own,
`IconEffectPainter`, `IconicMorphPainter` and `ShapeMorphPainter` are ordinary
`CustomPainter`s.

## What it costs

On a 2.1 GHz server core, painting one animated icon takes the UI thread 1 to 8 µs
of the 8,300 it has for a frame at 120 Hz. Reading an SVG takes about 13 µs and
working out a morph some 200, both once. Only the icon's own layer repaints, no widget
rebuilds, and an idle blink asks for no frames at all until the next one.

[`example/tool/benchmark.dart`](example/tool/benchmark.dart) measures it on your
own device.

## From 1.x

Most code runs unchanged, and looks better: icons are drawn at the weight they
were designed with, and filled ones are filled. The
[changelog](CHANGELOG.md#200) lists what to look at.

## License

[MIT](LICENSE) © Armanic Studio. The grammar of the SVG path reader follows Dan
Field's `path_parsing`; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
