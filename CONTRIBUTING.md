# Working on iconic_morph

## How it is put together

An SVG passes through four pairs of hands, each a file in `lib/src`:

1. **`svg/svg_path.dart`** reads the `d` of a path in one pass and says it again as
   absolute lines and cubics.
2. **`svg/svg_icon.dart`** reads the document around it: shapes, groups, transforms,
   styles, `viewBox`. What comes out is a list of inked shapes on a square box. Both
   of these are plain Dart, so `bin/bake.dart` runs the very code an app does, and a
   baked icon cannot differ from a parsed one.
3. **`polybezier.dart`** holds a line as a chain of cubics in packed storage, and
   answers whatever an animation asks of it: how long it is, the point some way
   along, any stretch of it cut out exactly, what it looks like turned in depth.
4. **`icon_geometry.dart`** lays the icon out on the 24-unit grid, sorts its lines
   into the pieces that move as one (`icon_contour.dart`), remembers how each is
   inked (`ink.dart`), and does the loading and caching.

What moves it:

- **`effects/`** has the effects of a single icon. Each is a function of the icon
  and the time, and nothing else.
- **`morph/morph_geometry.dart`** plans the morph in which one line travels: which
  line, where to, and by what route. `morph/flight.dart` finds the most graceful way
  across. `morph/icon_morph.dart` paints it.
- **`morph/shape_morph.dart`** plans and paints the morph in place: what holds
  still, where a gap opens, what fills in or fades, what becomes what. The matching
  and the blending are in `morph/shape_blend.dart`. `morph/likeness.dart` tells
  whether two parts are the same, `morph/shape_ink.dart` how much they have in common,
  `morph/shape_shift.dart` how far to one side of the other they are,
  `morph/shape_copy.dart` whether one icon is in the other as a whole, at another size,
  and `morph/shape_turn.dart` whether it is the other one after a quarter turn.
  `morph/shape_figure.dart` takes a solid apart into its edge and its holes. What two
  icons share, its `CommonGround`, stays where it is in the other morph as well.
- **`playback.dart`** decides when anything starts, rests, turns round or stops,
  once, for every widget. The widgets only say what that looks like.

## What keeps it what it is

- Flutter is the only dependency.
- At rest, and at either end of a morph, what is painted is exactly the still icon.
  Tests hold every effect and both morphs to that, pixel by pixel.
- An effect keeps no state, and does its own easing, so that it can be scrubbed,
  reversed and put in a sequence.
- A line that draws itself on or off gets its ends from `StrokeTaper`, and so never
  comes down to a dot.
- Painting allocates as little as it can: planning may take its time, a frame may
  not.
- Whatever is translucent is faded as a whole (`drawAsOne` in `ink.dart`), and no
  line shows through another. Nor does anything jump: where there is nothing between
  two things, one dissolves into the other (`dissolve`). Only a mitred corner that
  folds up on the way still loses its spike at once, as strokes do.
- While painting, a curve is asked with `at`, and not with `transform`, whose answers
  go up in steps.
- Tests measure how much ink lands where. There are no golden images to go stale
  with the next version of Flutter.

## Checks

```bash
dart format .
```

```bash
flutter analyze
```

```bash
flutter test
```

```bash
cd example && flutter test
```

CI runs these on the oldest Flutter supported and on the newest, but for the
formatting, which changes from one to the next and goes by the newest. It also
insists on full marks from [pana](https://pub.dev/packages/pana), which is what
pub.dev scores a package with.

One of the tests puts every widget through random events and holds what it shows and
says against its documentation. After a change to how something plays, give it more
to do:

```bash
flutter test test/random_test.dart --dart-define=RUNS=2000
```

`example/tool/benchmark.dart` says what a frame costs, and `example/tool/media.dart`
films the README's pictures again. Both explain themselves at the top.

## Releasing

1. Set the version in `pubspec.yaml` and give it a `## x.y.z` section in
   `CHANGELOG.md`.
2. Merge to `main`.
3. Push a tag: `git tag v2.0.0 && git push origin v2.0.0`.

The tag is tested, published to pub.dev and made into a GitHub release. What
pub.dev needs to be told once, before the first time, is at the top of
[`publish.yml`](.github/workflows/publish.yml). Should publishing fail for want of
it, tell pub.dev and run the failed jobs again.
