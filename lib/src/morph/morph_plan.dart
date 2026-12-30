/// @docImport 'icon_morph.dart';
library;

import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_contour.dart';
import '../motion.dart';

/// How the rest of the new icon arrives around the line that travelled to it.
enum MorphAssemble {
  /// Each piece draws itself on, as if by the same pen.
  trim,

  /// Each piece grows to size as it fades in.
  scale,

  /// Each piece swings in from edge-on, in 3D and at a constant stroke.
  flip3d,
}

/// How the rest of the old icon leaves once its line has set off.
enum MorphExit {
  /// Each piece draws itself back off, and dissolves before what is left of it
  /// is short enough to look like a dot.
  trim,

  /// Each piece fades where it is.
  fade,

  /// Each piece shrinks as it fades.
  scale,
}

/// How one icon becomes another as a single travelling line.
///
///  1. One line of the first icon is the traveller. It is chosen by the engine,
///     or by [sourceAnchor] or [sourceIndex].
///  2. Its head leaves along its own direction and flies a smooth curve
///     ([flightLaunch], [flightLand], [flightBow], [flightRunway]) to a line of
///     the second icon, chosen likewise, or by [heroAnchor] or
///     [heroTargetIndex].
///  3. The tail catches up ([headLead]), and the line comes to rest as part of
///     the new icon.
///  4. Meanwhile the rest of the old icon leaves ([exit]) and the rest of the
///     new one arrives ([assemble]).
///
/// The defaults make a good morph of any two icons. Name the lines when the
/// story matters, as when a pair of shoulders should become a smile:
///
/// ```dart
/// const IconMorphPlan(heroAnchor: Offset(12, 16))
/// ```
///
/// Points and distances are on a 24-unit box, whatever box the SVG was drawn
/// on.
@immutable
class IconMorphPlan {
  /// A plan with the given settings.
  const IconMorphPlan({
    this.duration = IconMotion.iconMorph,
    this.curve = IconicEase.flight,
    this.samples = 200,
    this.heroAnchor,
    this.heroTargetIndex,
    this.sourceAnchor = kSourceAnchor,
    this.sourceIndex,
    this.flightLaunch = 1.5,
    this.flightLand = 1.5,
    this.flightBow = -0.40,
    this.flightBias = 0.5,
    this.flightRunway = 2.0,
    bool? flightContained,
    this.headLead = 2.2,
    this.headFade = 0.45,
    this.flipStart = 0.55,
    this.flipStagger = 0.1,
    this.exitTaper = 0.5,
    this.exitFade = 0.75,
    this.assembleFade = 0.35,
    this.taperFloor = 1,
    this.assembleTaper = 0.18,
    this.perspective = 0.0028,
    this.assemble = MorphAssemble.trim,
    this.exit = MorphExit.trim,
    this.flipSource = false,
    this.flipTarget = false,
  }) : _contained = flightContained,
       assert(
         headLead >= 1,
         'headLead must be at least 1, or the tail would overtake the head',
       ),
       assert(
         flipStart >= 0 && flipStart <= 1,
         'flipStart is a point on the clock',
       ),
       assert(samples >= 2, 'a line needs two ends');

  /// How long the morph takes.
  final Duration duration;

  /// How the line accelerates along its way. The default leaves at once and
  /// settles slowly; [IconicEase.snap] springs instead.
  final Curve curve;

  /// How many points `MorphGeometry.resolveHeroLines` reports for each line. The
  /// morph itself travels the curves and does not sample.
  final int samples;

  /// Picks the line to land on: the piece of the second icon whose balance point
  /// is nearest here.
  final Offset? heroAnchor;

  /// Picks the line to land on by its place in the second icon's pieces. Wins
  /// over [heroAnchor].
  final int? heroTargetIndex;

  /// Picks the line that travels: the piece of the first icon whose balance
  /// point is nearest here.
  ///
  /// The default is the lower edge of the icon. It counts once the plan names the
  /// line to land on, or flips one. A plan that says nothing of either leaves the
  /// choice to the engine; see [choosesHeroes].
  final Offset? sourceAnchor;

  /// Picks the line that travels by its place in the first icon's pieces. Wins
  /// over [sourceAnchor].
  final int? sourceIndex;

  /// How gradually the flight takes off, as a share of the distance it covers.
  /// More carries it further in the direction it left before it turns.
  final double flightLaunch;

  /// How gradually it touches down, in the same way.
  final double flightLand;

  /// How far the flight swings out to one side, as a share of the distance it
  /// covers. The sign chooses the side, and 0 flies the straightest way.
  ///
  /// Between two lines that face opposite ways, a flight with no bow has to
  /// double back on itself in the middle.
  final double flightBow;

  /// Where along the flight [flightBow] peaks, 0..1.
  final double flightBias;

  /// How far the line runs dead straight at each end before the curve begins, in
  /// viewBox units. Never more than 45% of the distance.
  final double flightRunway;

  /// Whether the engine may fly more gently than the numbers above say, or bow
  /// to the other side, where they would take the line out of the icon's box or
  /// tie it in a knot, as a generous launch does between two lines that lie close
  /// together.
  ///
  /// Unless you say, it may as long as all of those numbers are the defaults.
  /// Once you have set one, they are taken at their word.
  bool get flightContained =>
      _contained ??
      (flightLaunch == _usual.flightLaunch &&
          flightLand == _usual.flightLand &&
          flightBow == _usual.flightBow &&
          flightBias == _usual.flightBias &&
          flightRunway == _usual.flightRunway);
  final bool? _contained;
  static const IconMorphPlan _usual = IconMorphPlan();

  /// How far ahead of the tail the head runs, at least 1. At 1 the line slides
  /// along at its own length; higher stretches it out over the flight.
  final double headLead;

  /// The share of the timeline by which the rest of the old icon has left. Each
  /// [exit] has a limit of its own, 0.45 for [MorphExit.trim] and 0.18 for the
  /// others, and the smaller of the two applies.
  final double headFade;

  /// The point on the timeline at which the rest of the new icon starts to
  /// arrive.
  final double flipStart;

  /// Delay from one arriving piece to the next, as a share of the timeline. It
  /// shrinks to fit an icon of many pieces.
  final double flipStagger;

  /// The point in a leaving piece's exit at which its line starts to thin.
  /// Has no effect unless [taperFloor] is below 1.
  final double exitTaper;

  /// How long a leaving piece takes to dissolve, counted from 1 down: 0.75 gives
  /// it a quarter of the timeline, about 160 ms, and 1 no time at all.
  ///
  /// It is always gone just before it would be too short to read as a line, so
  /// there is never a last dot left to blink out.
  final double exitFade;

  /// The share of its own draw an arriving piece takes to fade in. 0 turns it
  /// off, and each piece then starts on a dot.
  final double assembleFade;

  /// How thin a line may get as it leaves or arrives, as a share of its width.
  ///
  /// 1, the default, never thins it. Pieces leave one after another, so thinning
  /// them would show neighbours at different weights, and the icon would stop
  /// looking like one drawing. Below 1 also turns on [exitTaper] and
  /// [assembleTaper].
  final double taperFloor;

  /// The share of its own draw over which an arriving piece's line reaches full
  /// width. Has no effect unless [taperFloor] is below 1.
  final double assembleTaper;

  /// Perspective strength for [MorphAssemble.flip3d]; see
  /// `Projector3D.perspective`.
  final double perspective;

  /// How the rest of the new icon arrives.
  final MorphAssemble assemble;

  /// How the rest of the old icon leaves.
  final MorphExit exit;

  /// Sends the line off from its other end. By default an open line leaves from
  /// its right-hand end. On a ring, sends it round the other way.
  final bool flipSource;

  /// Lands the line the other way round. By default it joins an open line at the
  /// left-hand end.
  final bool flipTarget;

  /// Whether the plan leaves it to the engine which lines travel: it names
  /// neither, and flips neither.
  bool get choosesHeroes =>
      heroAnchor == null &&
      heroTargetIndex == null &&
      sourceIndex == null &&
      sourceAnchor == kSourceAnchor &&
      !flipSource &&
      !flipTarget;

  /// The default [sourceAnchor]: the lower edge of the icon.
  static const Offset kSourceAnchor = Offset(12, 20);

  /// The place in [targets] of the line this plan names to land on. While it
  /// [choosesHeroes], that is not the one a morph takes, which is
  /// `MorphGeometry.targetHero`.
  int resolveHeroTarget(List<IconContour> targets) =>
      _pick(targets, heroAnchor, heroTargetIndex);

  /// The place in [sources] of the line this plan names to travel. While it
  /// [choosesHeroes], see `MorphGeometry.sourceHero` in the same way.
  int resolveSource(List<IconContour> sources) =>
      _pick(sources, sourceAnchor, sourceIndex);

  /// A copy with the given settings changed.
  IconMorphPlan copyWith({
    Duration? duration,
    Curve? curve,
    int? samples,
    Offset? heroAnchor,
    int? heroTargetIndex,
    Offset? sourceAnchor,
    int? sourceIndex,
    double? flightLaunch,
    double? flightLand,
    double? flightBow,
    double? flightBias,
    double? flightRunway,
    bool? flightContained,
    double? headLead,
    double? headFade,
    double? flipStart,
    double? flipStagger,
    double? exitTaper,
    double? exitFade,
    double? assembleFade,
    double? taperFloor,
    double? assembleTaper,
    double? perspective,
    MorphAssemble? assemble,
    MorphExit? exit,
    bool? flipSource,
    bool? flipTarget,
  }) => IconMorphPlan(
    duration: duration ?? this.duration,
    curve: curve ?? this.curve,
    samples: samples ?? this.samples,
    heroAnchor: heroAnchor ?? this.heroAnchor,
    heroTargetIndex: heroTargetIndex ?? this.heroTargetIndex,
    sourceAnchor: sourceAnchor ?? this.sourceAnchor,
    sourceIndex: sourceIndex ?? this.sourceIndex,
    flightLaunch: flightLaunch ?? this.flightLaunch,
    flightLand: flightLand ?? this.flightLand,
    flightBow: flightBow ?? this.flightBow,
    flightBias: flightBias ?? this.flightBias,
    flightRunway: flightRunway ?? this.flightRunway,
    flightContained: flightContained ?? _contained,
    headLead: headLead ?? this.headLead,
    headFade: headFade ?? this.headFade,
    flipStart: flipStart ?? this.flipStart,
    flipStagger: flipStagger ?? this.flipStagger,
    exitTaper: exitTaper ?? this.exitTaper,
    exitFade: exitFade ?? this.exitFade,
    assembleFade: assembleFade ?? this.assembleFade,
    taperFloor: taperFloor ?? this.taperFloor,
    assembleTaper: assembleTaper ?? this.assembleTaper,
    perspective: perspective ?? this.perspective,
    assemble: assemble ?? this.assemble,
    exit: exit ?? this.exit,
    flipSource: flipSource ?? this.flipSource,
    flipTarget: flipTarget ?? this.flipTarget,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IconMorphPlan &&
          other.duration == duration &&
          other.curve == curve &&
          other.samples == samples &&
          other.heroAnchor == heroAnchor &&
          other.heroTargetIndex == heroTargetIndex &&
          other.sourceAnchor == sourceAnchor &&
          other.sourceIndex == sourceIndex &&
          other.flightLaunch == flightLaunch &&
          other.flightLand == flightLand &&
          other.flightBow == flightBow &&
          other.flightBias == flightBias &&
          other.flightRunway == flightRunway &&
          other._contained == _contained &&
          other.headLead == headLead &&
          other.headFade == headFade &&
          other.flipStart == flipStart &&
          other.flipStagger == flipStagger &&
          other.exitTaper == exitTaper &&
          other.exitFade == exitFade &&
          other.assembleFade == assembleFade &&
          other.taperFloor == taperFloor &&
          other.assembleTaper == assembleTaper &&
          other.perspective == perspective &&
          other.assemble == assemble &&
          other.exit == exit &&
          other.flipSource == flipSource &&
          other.flipTarget == flipTarget;

  // Past the twenty values Object.hash takes.
  @override
  int get hashCode => Object.hashAll([
    duration,
    curve,
    samples,
    heroAnchor,
    heroTargetIndex,
    sourceAnchor,
    sourceIndex,
    flightLaunch,
    flightLand,
    flightBow,
    flightBias,
    flightRunway,
    _contained,
    headLead,
    headFade,
    flipStart,
    flipStagger,
    exitTaper,
    exitFade,
    assembleFade,
    taperFloor,
    assembleTaper,
    perspective,
    assemble,
    exit,
    flipSource,
    flipTarget,
  ]);

  /// By [index] if there is one, else nearest to [anchor], else the longest,
  /// with rings marked down so that a frame does not win by default.
  static int _pick(List<IconContour> cs, Offset? anchor, int? index) {
    if (cs.isEmpty) return 0;
    if (index != null) return index.clamp(0, cs.length - 1);

    if (anchor != null) {
      var best = 0;
      var bestD = double.infinity;
      for (var i = 0; i < cs.length; i++) {
        final d = (cs[i].centroid - anchor).distanceSquared;
        if (d < bestD) {
          bestD = d;
          best = i;
        }
      }
      return best;
    }

    var best = 0;
    var bestLen = -1.0;
    for (var i = 0; i < cs.length; i++) {
      final c = cs[i];
      final len = c.length * (c.isClosed ? 0.6 : 1.0);
      if (len > bestLen) {
        bestLen = len;
        best = i;
      }
    }
    return best;
  }
}
