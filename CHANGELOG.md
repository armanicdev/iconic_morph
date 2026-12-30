# Changelog

## 2.0.0

**The same idea on a new engine.** Icons used to be turned into points along their
lines. Now everything works on the curves the SVG drew, and SVG is read the way a
browser reads it. Motion is smoother, most of it costs a fraction of what it did,
and icons look like themselves: of 10,000 from 18 popular sets, 1.10.0 drew 64%
visibly differently from Chromium, and this release 0.6%.

### Upgrading

Most code compiles and runs as it is. What to look at:

- **Icons keep their own weight.** Each is drawn at the stroke width its SVG names,
  or at 1 where it names a stroke but no width, as SVG has it, and with its own caps
  and joins. All of them used to be 2 units wide with round ends. `strokeWidth: 2`
  brings that width back.
- **Silhouettes are filled**, at rest and in motion. An SVG that names neither a
  `fill` nor a `stroke` is a solid one, as browsers have it, unless something else
  about it says that it is a line drawing. It used to be drawn as an outline, and a
  solid icon turned into one as it moved.
- **Size and colour come from the `IconTheme` too**, so an icon in an
  `IconButton`, a tab or a navigation bar looks as an `Icon` there would. The
  colour of the text still counts wherever that is set closer by. `size` and
  `strokeWidth` are nullable on every widget and painter, null being "whatever is
  right here".
- **Every icon is laid out on a 24-unit grid**, whatever its `viewBox`. Nothing
  changes for icons drawn on 24 units. For any other, the anchors, distances and
  widths you pass are now on that grid. So is an `IconGeometry` you build yourself,
  whatever box you give it.
- **`IconInboxRiffle` sheets rise back from below**, as its documentation always
  said. A negative `rise` drops them from above, as before.
- **Broken path data throws a `FormatException`** that says where, not a
  `StateError`. An icon in a widget is reported the way a missing image is.
- **Under reduced motion, `onSettled` comes when the morph would have ended**, not
  at once. A flow that waits for it keeps its pace, and one that answers with the
  next icon does not flash through them.
- **Bake again.** A manifest from an earlier release still loads, but it holds bare
  paths, so its icons look as they did until `dart run iconic_morph:bake` has written
  it anew. A `resolver` supplies no more than that either. If what you have is SVGs,
  the new `IconGeometry.bundle` does.
- **Letting go of `scrub`**, by setting it back to null, carries a morph on to its
  end, or with `autoplay: false` back to its start. It used to drop back to the first
  icon.
- **An action asked for during a morph** is played once the hero rests. It used to be
  ignored.
- **Flutter 3.29 or newer.** The last release asked for Dart 3.10 and so, in
  effect, for Flutter 3.38.

And below the widgets:

- `IconGeometry.pieces` are what moves: each line of an outline, and each figure of
  a solid icon together with its holes. `heroTargetIndex`, `sourceIndex` and
  `accentIndices` count those.
- The pen an effect of yours is handed fills a solid icon, where it always stroked.
  One that draws `contours` one by one fills in the holes. Draw the pieces instead,
  with `piece.paint(canvas, paint)`.
- `MorphGeometry` has no `master`, `cum`, `samples` or public constructor any more.
  Ask `pointAt`, `tangentAt` and `lTot` instead. `srcRest` and `flips` hold pieces.
  `still` and `gaps` are new, and a painter of your own has to draw them: what the two
  icons share is there now, and not among those. Where nothing `travels`, the route
  leads nowhere.
- `ShapeMorphGeometry.still`, `exits` and `enters` hold pieces too, and
  `ShapeMorphPair` has no public constructor. `gaps` is new, and a painter of your
  own has to draw it: an outline that is only interrupted in the other icon is there
  now, and not among the pairs. A part may be in several of those, as a solid is with
  each line it takes the place of.
- `Projector3D.matrixFor` and `projectInto` are gone, and with them the bundled
  `Matrix4` and `Vector3`. `project` and `projectPolyline` are still there.
- `samples` and `sampleStep` only decide which points your own code sees. Nothing
  the package draws depends on them.
- An effect that *implements* `IconEffect`, rather than extending it, needs a
  `double get stillFrom => 1;` and a `bool get endsAtRest => true;`. One that extends
  an effect of the package adds its own settings to `props`, or a change of them goes
  unnoticed. And one that takes the icon away, so that at 1 it is not itself, says
  that `endsAtRest` is false, or it snaps back when it is stopped.
- `IconImage.asset` and `IconImage.svg` take a `String`, no longer a `String?`.
- A `timeScale` of 0, and an `IconStep` or a `flipStart` that leaves 0..1, fail an
  assertion.
- `useManifest` no longer goes through `resolver`, so one cannot wrap the other.

### Added

- **`IconicShapeMorph.toggle`** and **`IconicMorph.toggle`**: two icons and a
  `bool`. They morph when it changes, turn round in mid-air when it changes back,
  and never animate just for having appeared.
- **SVG as icon sets write it**: every basic shape, groups, transforms, inline
  styles, simple `<style>` rules, `<use>`, opacity, both fill rules, a width, caps
  and joins for each shape, and any `viewBox`. Two-tone icons keep both tones, and
  an artboard left behind the icon does not cover it.
- **Solid icons take part in everything.** They are drawn on as an outline that
  floods, turn in 3D without vanishing edge-on, and morph into outlines and back.
- **What two icons share stays where it is.** The circle round a tick does not move
  while the tick becomes a cross. A line that is interrupted to let a slash through
  opens a gap (`ShapeMorphGap`), and the shackle of a padlock lifts by its end. That
  goes for both morphs: what is left bends, slides, leaves or arrives in the one, and
  travels in the other.
- **A shape morph knows a thing when it sees it again.** An outline fills in where it
  is when the other icon is its solid form. Where a solid has only been cut or opened,
  or has got a detail more, no more than that fades, and if the rest has moved over to
  make room for it, it slides. A heart that comes back in a circle changes its size, and
  nothing else about it, while the circle draws itself around it. And a tile comes up
  behind the sign that is then cut out of it.
- SVG markup wherever an icon is asked for, and `IconicMorph.svg`, which the README
  had been promising.
- `onEnd` on `IconicAnimatedIcon`, `IconicMorph`, `IconicShapeMorph` and
  `IconicBlurSwap`; `reverse` and `scrub` on `IconicShapeMorph`.
- `IconGeometry.precache`, for icons that must be there on the first frame, and
  `IconGeometry.bundle`, for SVGs that live somewhere other than the app's assets.
- For effects of your own: `IconPiece`, `IconGeometry.paint` and `pen`,
  `IconContour.pointAt`, `tangentAt`, `bounds` and `appendRange`,
  `IconEffectEquality`, `IconEffect.stillFrom` for a loop that acts and then waits,
  and `IconEffect.endsAtRest` for one that does not leave the icon as it found it.
- A flight keeps inside the icon's box, or inside a frame that stays, turns no more
  tightly than it has to, and does not cross itself. One whose numbers you set
  yourself is flown as you say, unless you turn `IconMorphPlan.flightContained` on.
- `IconTrace.glow`, the colour of the light.
- The widget inspector shows which icon each widget has and what it does with it.
- `iconic_morph:bake` reads every path as it goes, names the icons it cannot read,
  and then writes nothing, rather than a manifest with some of them missing.

### Changed

- A shape morph matches all the parts of two icons at once, like with like, so that
  they travel as little as they can. Where it could be one as well as another, the icon
  stays balanced on the way: a menu becomes a cross out of its outer bars, not out of
  the middle one and a neighbour.
- `IconicMorph` tries several lines and several ways across, and flies the one that
  looks best, unless the plan says which. What arrives does not wait where no line has
  to travel, so a minus becomes a plus at once.
- A tick is drawn short leg first, as a hand writes it. Lucide's and Feather's are
  stored the other way round, and used to be drawn backwards.
- `IconTrace` is one even comet where it was a string of beads, and dims the icon a
  little when there is no brighter colour for it to turn.
- `IconLineShrink` shortens a line along its own slant, and without thinning it.
- An `IconSequence` shows the icon until its first step sets out. It used to show
  nothing.
- Curves are worked out to the last digit. Flutter's own answers go up in steps, and
  a line that travels far showed them in a large icon that was scrubbed or played
  slowly.
- Changing an `IconicMorphHero` again during a morph turns it round, or carries on
  from the nearer end. It used to finish the one before it set off on the next.
  `onSettled` comes once for each icon it is given, when it rests on it.
- A loop sets off from the pose the icon rests in, and is brought back to it before
  the icon does anything else. Stopping an effect or a morph does the same. They
  all used to snap.

### Fixed

- **Reduce Motion on an iPhone or iPad was ignored.** iOS has a setting of its own
  for it, which Flutter reports apart from Android's. It is heeded now, also when it
  is switched while the app is open.
- Two morphs in a row, or a slow asset, could leave an `IconicMorphHero` on the
  wrong icon, cut a morph short, or throw.
- `play()` before an icon had loaded was lost, and so was one in the same handler
  as the `setState` that brought the icon. A `stop()` there did not keep it from
  playing.
- Rebuilding a parent restarted an animation whose effect was not `const`.
- Some plays from a controller ignored reduced motion.
- `strokeWidth` was dropped while an icon loaded, and when a hero came to rest.
- `IconicMorphSequence` did not notice `autoplay` or `loop` changing, and stopped
  for good at the same icon twice in a row or one that would not load.
- Turning `autoplay` on did nothing for an `IconicAnimatedIcon` or an `IconicMorph`
  that was there already.
- `IconicBlurSwap` popped when it was changed half way, and flickered on the web.
- Closed outlines wrung through themselves in a shape morph, and icons from sets of
  different sizes came out at the wrong one.
- The travelling line of a morph could swing out of the icon's box, and short lines
  such as the rays of a sun blinked to half strength as their turn to leave came.
- Lines showed darker where they cross in a translucent colour, such as that of a
  disabled button. It now fades the icon as a whole.
- `IconDetailSpin` made an icon of a single part disappear, `IconInboxRiffle` hid
  whatever is drawn over the tray, and `IconTrimDraw(reversed: true)` showed nothing
  until it was played.
- Overlapping steps of an `IconSequence` did not cross-fade.
- Icons were cut off at the edges of their box, and sat to one side in a box that
  was not square.
- Many widgets asking for one icon at once each parsed it, and markup was parsed
  anew by every one that showed it.
- Hot reload kept showing the old version of an edited SVG.
- An idle `IconBlink` kept the screen drawing at full rate between blinks. It now
  asks for no frames at all until the next one.

### Faster

Microseconds of the UI thread to paint one icon for one frame, in a release build
on a 2.1 GHz Xeon. The effects left out cost about what they did.

| | 1.10.0 | 2.0.0 |
| --- | ---: | ---: |
| `IconicMorph` | 13.5 | 4.3 |
| `IconicShapeMorph` | 10.0 | 3.7 |
| `IconSpin3D` | 6.4 | 2.4 |
| `IconTrimDraw` | 3.4 | 1.9 |
| `IconDetailSpin` | 7.3 | 3.0 |
| `IconGridPop` | 6.7 | 2.9 |
| `IconLineShrink` | 4.3 | 3.0 |
| `IconBlink` | 2.2 | 1.0 |
| `IconInboxRiffle` | 180 | 3.8 |
| reading an SVG, once | 55 | 13 |

The raster thread gains as well: 144 morphs on one screen take a software renderer
4.8 ms a frame, where they took 16.0. Working out a morph takes longer than it did,
some 200 µs instead of 25, for the sake of a better one. It happens once for a pair of
icons, though, and no longer for every widget that shows them.

## 1.10.0

**A blur cross-dissolve — the platform "replace" beat, for icons that are
not siblings.**

### Added

- `IconicBlurSwap(icon, …)` — change `icon` and the glyph on screen softens,
  thins and shrinks out of focus while the new one sharpens and springs into
  place over the same centre. For a control that changes state between two
  unrelated glyphs (copy → check, play → pause), where a path morph would
  draw a meaningless in-between shape and a plain cross-fade shows two
  ghosts. Knobs: `blur` (peak sigma, viewBox units), `shrink`, `duration`,
  `strokeWidth`. Re-arms from whatever is on screen when `icon` changes
  mid-swap; honours reduce-motion by snapping. The blur is a mask filter on
  the glyph's own paint — no offscreen layer.
- `BlurSwapFrame` + `BlurSwapPose` — the swap's timing law on a 0..1 clock
  (outgoing gone by 55%, incoming from 25%, focus and opacity on ease-in /
  `arrive`, the incoming scale on the `snap` spring), exposed so a host that
  paints its own glyphs can play the identical beat.
- `IconMotion.iconSwap` (380 ms) — the swap's default beat.

## 1.9.0

**The easing vocabulary is total — nothing moves on an unnamed curve.**

### Added

- `IconicEase.arrive` — deceleration-only ease-out (`Curves.easeOutCubic` as a
  named profile): the workhorse of triggered single-shot detail. Every effect
  default that decelerates now rides this name, so re-tuning the whole
  library's "settle" feel is one edit instead of a hunt.

### Changed

- Every effect default and internal profile now speaks `IconicEase`:
  trim-draw and spin-3D ride `glide`, converge / lock-engage / inbox-riffle /
  detail-spin ride `arrive` (all byte-identical to the curves they replace —
  zero visual change), and the detail spin keeps its deliberate
  `easeInOutCubicEmphasized` turn.
- Trace and weight-pulse step up from `easeInOut` to `glide`
  (`easeInOutCubic`) — the same symmetric shape with a slightly more confident
  middle, matching the rest of the vocabulary. The one intentional (and
  subtle) visual refinement in this release.

## 1.8.1

**Developer-freedom pass — no widget locks you to the engine's defaults.**

### Added

- `strokeWidth` on every drop-in widget — `IconicAnimatedIcon`, `IconicMorph`,
  `IconicShapeMorph`, `IconicMorphHero`, `IconicMorphSequence` — carried
  through every phase (intro / morph / action / idle). The painters always
  supported it; now an icon system drawn at 1.5 or 3 units never has to
  hand-drive a painter just to keep its own line weight.

### Fixed

- Shape-morph stagger is normalized against the contour count: a busy icon
  with many unpaired contours could cascade its exit/enter window into a
  zero-or-negative width. Each contour now always keeps at least 40% of the
  window to move in.
- `IconicSpringCurve` asserts (in debug) when a strongly negative `velocity`
  leaves the spring short of its target at `t = 1` — previously the
  normalization silently flipped and inverted the whole curve.

## 1.8.0

**The easing vocabulary — pick a velocity profile by feel, on both morphs.**

### Added

- `IconicEase` — the engine's curated curve vocabulary:
  - `glide` — symmetric ease-in-out, the calm profile for passive changes;
  - `flight` — fast-launch ease-out, the worm's signature clock (bit-identical
    to the previously hardcoded `Cubic(0.25, 1.0, 0.5, 1.0)`);
  - `snap` — a **critically-damped spring** with genuine launch velocity: the
    profile platform-native motion rides. Responds on the first frame, closes
    most of the distance by half-time, settles on an exponential tail.
- `IconicSpringCurve(omega, velocity)` — the tunable spring behind `snap`, a
  plain `Curve` (with value equality) so any controller can ride it. Keep
  `velocity < omega` and it is strictly monotone — no overshoot, the right law
  for stroke geometry.
- `IconMorphPlan.curve` — the worm's temporal ease is now a plan knob
  (default `IconicEase.flight`, so existing morphs are unchanged). In
  `copyWith` / `==` / `hashCode` like every other knob, direction-aware on
  reverse plays.
- `ShapeMorphSpec.colorCurve` — the ink's own clock. Null (default) follows
  `curve` exactly; set it when the colour story should lead or trail the
  bending geometry.
- `IconMotion.shapeMorph` (460 ms) — the shape morph's own beat.

### Changed

- **The shape morph is snappy now.** `ShapeMorphSpec.curve` defaults to
  `IconicEase.snap` (was the symmetric `easeInOutCubic`) and
  `IconicShapeMorph.duration` defaults to `IconMotion.shapeMorph` (460 ms, was
  `iconMorph`'s 640 ms): a triggered sibling swap launches like it was caused
  and settles like silk. Pass `curve: IconicEase.glide` (and the old duration)
  to restore the 1.7.0 feel.

## 1.7.0

**The shape morph — a second morph instrument, for icons that are siblings.**
`IconicMorph` (the worm) is built for icons that share nothing: one hero line
flies a flight path while the rest of the target draws itself on. Between two
icons that share most of their drawing — a framed glyph whose centre mark is
the only thing that changes — the worm retracts and re-draws the shared chrome
around a tiny hop, and the transition reads as the icon flickering apart.

### Added

- `ShapeMorphGeometry.build(from, to, spec)` — the pure precompute:
  - contours present in BOTH icons are detected geometrically (no
    configuration) and held perfectly still as one prebuilt chrome path;
  - remaining features are PAIRED and point-lerped — resampled to a common
    count and direction-aligned (`PathMorph.alignTo`), so the line itself
    bends from one feature into the other at constant stroke weight;
  - anything unpaired pen-retracts out / draws on under the trim-end laws
    (`StrokeTaper.exitAlpha` / `StrokeTaper.emerge` — no terminal-dot frames,
    no opacity pops).
- `ShapeMorphSpec` — explicit `(fromAnchor, toAnchor)` pairings for
  choreography that is a design decision ("the smile becomes the dot"),
  greedy `autoPair` for the rest, plus timing/cascade knobs and the ONE
  eased clock (`easeInOutCubic` by default — a front-loaded launch curve on
  an in-place becoming reads as a snap, learned the hard way).
- `ShapeMorphPainter` — drive it with any `Animation<double>`; carries a
  begin→end ink for the morphing shapes AND a separate begin→end ink for the
  still chrome, both lerped on the same clock as the geometry, so a verdict
  can arrive in its own colour without a snap.
- `IconicShapeMorph` — the drop-in widget (autoplay / controller /
  reduced-motion settles on the target frame).


## 1.6.0

**A trim has two ends, and now both of them fade.** Every release up to here
only ever faded the trim-OUT. A trim-IN still arrived at full opacity on its
first frame — the ink popped into existence and *then* drew — which reads as
exactly the same hard edge, and a conspicuous one, because a round-capped stroke
shorter than its own width is a dot. The fade is now symmetric, and applied at
every trim end in the engine rather than only in the morph's exit.

### Added
- **`StrokeTaper.emerge(local, span)`** — the fade in, mirror of `dissolve`.
- **`IconMorphPlan.assembleFade`** (default `0.35`) — the share of an arriving
  contour's own draw spent fading in. ≈100 ms at the default duration, settled
  at a third of the draw. `0` disables it.
- **`IconTrimDraw.fade`** (default `StrokeTaper.kEndFade`, `0.35`) — fades the
  ink in as the pen starts, or out as a `reversed` erase finishes.
- `StrokeTaper.kEndFade` — the shared default share.

### Changed
- `MorphAssemble.trim` fades in (`icon_morph.dart` previously passed no alpha at
  all on that path).
- `IconDetailSpin`'s accent fades out as its drain empties and back in as the
  redraw starts, instead of blinking off and on at full opacity.
- Both spans are fractions of quantities that are LINEAR in time, so they are
  real durations — the 1.5.0 lesson applied to the entrance.

## 1.5.0

**The dissolve is measured in real time, and now actually lasts.** 1.4.0 put the
fade in the right place — ending at the dot horizon — but specified its length as
a quarter of the exit's *progress*. Progress is smoothstepped across each
contour's window, so that quarter landed exactly where the smoothstep moves
fastest: 19% of the window, **43 ms, under three frames at 60 Hz**. On paper a
quarter; on screen a cut. It is now a quarter of the **timeline** — 160 ms, ten
frames at 60 Hz and nineteen at 120 Hz.

### Added
- **`StrokeTaper.unSmooth(y)`** — inverse of the Hermite smoothstep, which is
  what converts a point in progress space back into the window's real time.
- **`StrokeTaper.dissolve(t, end, span)`** — the fade in timeline units. The
  morph feeds it the dot horizon mapped through `unSmooth`, so the dissolve both
  lasts a real duration and finishes before the ink could become a dot.

### Changed
- `IconMorphPlan.exitFade` (still `0.75`) now means *the dissolve spans the last
  quarter of the animation*, not of the exit's progress.
- The trim exit window widens from `0.35` to `0.45` of the timeline, so the
  un-draw reads at full ink for ~60 ms before the dissolve starts instead of the
  two overlapping into one hurried beat. The ink is still gone by t ≈ 0.35, well
  before the target assembles at `flipStart` 0.55.
- `StrokeTaper.exitAlpha` (progress space) is kept for callers that have no
  timeline, but the morph no longer uses it.

## 1.4.0

**The dissolve is anchored to the geometry, not to the clock.** 1.3.0 faded a
leaving contour's alpha over the last quarter of its exit, ending when its length
ended — which still showed the dot. A stroke becomes a round-cap dot a good
stretch *before* its length reaches zero (at 2 stroke-widths of remaining
length), and a clock-timed fade was still at 30–70% alpha there. So the dot was
visible, then cut. The fade now **finishes at the dot horizon** and nothing is
drawn past it: a trim-out has no dot frame at all, by construction.

### Added
- **`StrokeTaper.dotHorizon(fullLength, [strokeWidth])`** — the exit progress at
  which a retracting contour stops reading as a line. Capped at half a contour's
  length, so a hair-length authored dot (a keyhole) fades over its own second
  half instead of being deleted on frame one.
- **`StrokeTaper.exitAlpha(prog, fadeStart, fullLength, [strokeWidth])`** — the
  dissolve that ends there. The requested span (`1 - fadeStart`, e.g. the last
  quarter) is honoured but slid earlier, per contour, by its own length.
- `StrokeTaper.kDotWidths` (2) — how many stroke-widths of length a stroke needs
  to still read as a line.

### Changed
- `MorphExit.trim` uses `exitAlpha`. `IconMorphPlan.exitFade` keeps its name and
  `0.75` default but now means *the dissolve spans the last quarter*, not *it
  starts at 0.75*.
- `StrokeTaper.fade` (the clock-anchored version) is retained for custom effects
  that have no geometry to anchor to.

## 1.3.0

**Weight is never modulated; the exit vanishes by alpha.** Thinning ink is
per-contour, and a staggered exit therefore paints neighbouring contours at
different weights — the glyph stops reading as one balanced drawing. So the
taper is off by default and an alpha dissolve over the last quarter of the exit
is the whole vanish. It also solves the terminal dot properly: a round-capped
stroke shorter than its own width *is* a dot, and no length curve can hide that,
but a transparent one is simply not there.

### Changed
- **`IconMorphPlan.taperFloor` now defaults to `1`** — stroke weight untouched at
  both ends. `exitTaper` / `assembleTaper` remain, inert until the floor is
  lowered.
- **`StrokeTaper.kFloor` is `1`**, and the new `StrokeTaper.exitWeight` /
  `entryWeight` fold in the rule that a floor of 1 bypasses the taper *and* the
  no-dot clamp together. There is no middle setting where weight is modulated
  only for degenerate geometry.
- `IconTrimDraw` and `IconDetailSpin` are back to constant weight (1.1.0 had put
  the no-dot clamp on them; same balance argument applies).
- `IconMorphPlan.exitFade` (`0.75`) is now the documented vanish, not a finisher
  for the taper.

## 1.2.0

**The lift is a thin-then-dissolve, not a thin-to-nothing.** 1.1.0 removed the
terminal dot by tapering ink to zero width, but a stroke that keeps thinning
reads as starving rather than as a pen lifting — and it still ends on a hard cut
at whatever width the last visible frame had. The taper now stops at half weight
and an alpha dissolve over the end of the exit does the removing.

### Added
- **`StrokeTaper.fade(prog, start)`** — the dissolve: alpha 1 → 0 over the end of
  a trim-out.
- **`StrokeTaper.kFloor`** (0.5) and a `floor` parameter on `out` / `into`.
- **`IconMorphPlan.exitFade`** (default `0.75`) — where the dissolve starts.
  `1` disables it (removal by length alone).
- **`IconMorphPlan.taperFloor`** (default `0.5`) — how thin a taper may ever take
  the stroke, at either end. `1` = never thin.
- `StrokeTaper.weighted` takes an `alpha:` argument and returns `null` once
  fully faded, so a dissolved stroke skips its draw entirely.

### Changed
- `StrokeTaper.out` now eases to `floor` instead of to 0; `StrokeTaper.into`
  ramps *from* `floor` instead of from 0.
- `MorphExit.trim`'s length now tracks its (already smoothstepped) window
  progress directly. Both front-loaded curves tried on top of it — 1.0.x's
  `easeOutCubic` and 1.1.0's `easeOutQuad` — turned the ink into a stub while it
  was still fully opaque, which is the very thing that reads as a dot.

## 1.1.0

**The ink now runs out.** A trim-path that animates length alone cannot vanish
cleanly: a round-capped stroke shorter than its own width *is* a dot, so every
un-draw used to end on a fixed-size dot that then blinked out of existence, and
every draw-on began by stamping one. Ink is now weighted by the length it has,
so a stroke starts and finishes as a stroke.

### Added
- **`StrokeTaper`** — the weight law for a trim-path end, and the one home for
  it: `out` (the pen lift), `into` (the nib pressing down), `lengthClamp` (the
  unconditional no-dot safety net — ink is never wider than a third of the
  length it has left), and `weighted`, which returns the `Paint` to stroke with
  or **`null` once the ink is spent**. That null matters: `strokeWidth = 0` is
  Skia's *hairline* mode (a 1px line), not invisibility, so a width animated to
  zero would otherwise end on a flash. Below a minimum renderable width it holds
  the floor and pays the remainder in alpha, so the vanish stays smooth instead
  of aliasing into sub-pixel shimmer.
- **`IconMorphPlan.exitTaper`** (default `0.5`) — where in a leaving contour's
  exit its weight starts running out. `1` restores constant weight.
- **`IconMorphPlan.assembleTaper`** (default `0.18`) — how much of an arriving
  contour's draw-on the nib takes to reach full weight. `0` disables it.

### Changed
- `MorphExit.trim` no longer double-eases. The per-contour window is already a
  Hermite smoothstep; an `easeOutCubic` on top of it spent 99% of the length in
  the first 70% of the exit and then parked the remaining stub on screen for the
  rest — which is what read as "a dot that hangs, then cuts". One `easeOutQuad`
  now shapes it: still decisive (three quarters of the ink gone by the midpoint,
  clearing well before the target assembles), without the park.
- `MorphAssemble.trim`, `IconTrimDraw` (both directions, continuous and bloom)
  and `IconDetailSpin`'s accent trim all carry the no-dot law. Genuine authored
  dots — contours whose whole length is a hair — keep full weight and shrink
  out, rather than being erased for being short.
- `IconMorphPlan.hashCode` moved to `Object.hashAll`: the field list passed
  `Object.hash`'s 20-argument ceiling, where a further field would have been
  silently dropped from the hash.

## 1.0.2

- Packaging & docs only — no API or behaviour changes. Rename the vendored
  `path_parsing` MIT notice from `LICENSE_path_parsing` to
  `THIRD_PARTY_NOTICES.md` so hosts report a single project license (MIT)
  instead of two. Dan Field's notice is retained in full as MIT requires.

## 1.0.1

- Packaging & docs only — no API or behaviour changes. Use the canonical MIT
  license text so GitHub and pub.dev detect the license cleanly, and point the
  author link at the pub.dev publisher page.

## 1.0.0

Initial public release on pub.dev.

### Animations
- **`IconicMorph`** — path-level cross-icon morph: a travelling "worm" rides a
  quintic-Hermite flight curve from one glyph to the next, with decoupled
  assemble (trim / scale / 3D-flip) and exit (un-draw / fade / scale) modes.
- **`IconicAnimatedIcon`** + effect catalog — `IconSpin3D` (constant-stroke 3D
  spin/unlock/flip), `IconTrimDraw`, `IconTrace`, `IconBreathe`, `IconBlink`,
  `IconConverge`, `IconWeightPulse`, `IconDetailSpin`, `IconGridPop`,
  `IconLineShrink`, `IconShuffle`, `IconInboxRiffle`, `IconLockEngage`.
- **`IconicMorphHero` / `IconicMorphSequence`** — declarative multi-state morph
  (one element, no remounts → no flicker).
- **`IconImage`** — dependency-free static icon; strokes the parsed SVG path at a
  constant width, pixel-consistent with every animated effect at rest.

### Foundations
- **Zero runtime dependencies** — the SVG path parser and the 4×4 matrix math are
  vendored in-tree; a consumer's `flutter pub get` pulls in nothing beyond the
  Flutter SDK.
- **`IconGeometry.useManifest()` / `IconGeometry.resolver`** — read geometry from
  a baked JSON manifest instead of parsing SVG at runtime (cheaper, and you can
  ship no SVGs).
- **`dart run iconic_morph:bake <svg-dir> <out.json>`** — generate that manifest
  from a folder of SVGs.
- Reduced-motion aware (`IconMotion.reduced`): effects snap to their end state.
- Bundled demo glyphs — `MorphIcons.user` / `.face` / `.lock`.
