/// @docImport 'blur_swap.dart';
library;

import 'package:flutter/widgets.dart';

/// How long things take. Every animation in the package gets its default
/// duration from here, so that they feel like one family.
abstract final class IconMotion {
  /// A plain beat, for motion of your own that should sit with the rest.
  static const Duration base = Duration(milliseconds: 200);

  /// A full 3D turn.
  static const Duration iconSpin = Duration(milliseconds: 820);

  /// Swinging in from edge-on.
  static const Duration iconFlipIn = Duration(milliseconds: 560);

  /// Drawing a whole icon on.
  static const Duration iconDraw = Duration(milliseconds: 720);

  /// One breath in, or out.
  static const Duration iconBreathe = Duration(milliseconds: 1600);

  /// Several beats in a row, such as a lock engaging.
  static const Duration iconSequence = Duration(milliseconds: 760);

  /// Answering a press.
  static const Duration iconPress = Duration(milliseconds: 400);

  /// Answering a press more quietly, as a navigation bar should.
  static const Duration iconPressCalm = Duration(milliseconds: 360);

  /// Light running the length of an icon.
  static const Duration iconTrace = Duration(milliseconds: 1200);

  /// An icon assembling from its pieces.
  static const Duration iconConverge = Duration(milliseconds: 640);

  /// A pulse of stroke weight.
  static const Duration iconWeightPulse = Duration(milliseconds: 520);

  /// One icon giving way to another in an [IconicBlurSwap]. Between a press and
  /// a morph: long enough to see the focus go, short enough to feel like the tap
  /// did it.
  static const Duration iconSwap = Duration(milliseconds: 380);

  /// One swing of an idle tilt.
  static const Duration iconIdleTilt = Duration(milliseconds: 2600);

  /// From one blink to the next.
  static const Duration iconBlink = Duration(milliseconds: 3200);

  /// A morph whose line travels.
  static const Duration iconMorph = Duration(milliseconds: 640);

  /// A morph in place. Shorter than [iconMorph]: nothing travels, and what looks
  /// considered in a flight looks sluggish on the spot.
  static const Duration shapeMorph = Duration(milliseconds: 460);

  /// A slow sweep of light that keeps coming round.
  static const Duration shimmerSweep = Duration(milliseconds: 3600);

  /// Whether the system asks for reduced motion. The widgets here then show
  /// where a motion ends instead of playing it.
  ///
  /// Read it in `didChangeDependencies` or `build`, not in a listener or after an
  /// await, where the widget may have left the tree. Reading it does not make a
  /// widget rebuild when Reduce Motion is switched on an iPhone or iPad. Those
  /// here notice by themselves. One of yours can look again when a
  /// [WidgetsBindingObserver] is told `didChangeAccessibilityFeatures`.
  static bool reduced(BuildContext context) =>
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
      // What iOS calls Reduce Motion is a flag of its own, and the one above
      // says nothing about it.
      WidgetsBinding.instance.accessibilityFeatures.reduceMotion;
}
