/// @docImport 'morph/morph_plan.dart';
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'icon_effect.dart';

/// How a line should end as it draws itself on or off.
///
/// Shortening a line is not enough to make it leave cleanly. A round-ended
/// stroke shorter than it is wide is a **dot**, so a line that only gets shorter
/// ends on one, which then blinks out; and a line that only gets longer begins
/// by popping one into being. Nor does thinning it to nothing help: a stroke
/// width of 0 is not invisible, it is a hairline.
///
/// What works is alpha, timed by the line itself:
///
///  * [dissolve] takes a leaving line out, finished by its [dotHorizon], the
///    moment it would stop looking like a line;
///  * [emerge] brings an arriving one in, over the first part of its draw.
///
/// Thinning is here too, for a deliberate pen lift ([out], [into]), but off by
/// default: pieces of an icon leave one after another, and at different weights
/// they stop looking like one drawing.
///
/// Every method is a plain function of its arguments, so an animation scrubbed
/// or played backwards goes back through exactly the same states.
abstract final class StrokeTaper {
  /// The default for how thin a line may get, as a share of its width: 1, never
  /// thinned.
  static const double kFloor = 1;

  /// With thinning on, a line is never wider than its length over this. Fatter
  /// than that it reads as a blob.
  static const double kLengthRatio = 3;

  /// The thinnest a line is drawn, in viewBox units. Below this it stops looking
  /// thinner and starts to break up, so [weighted] holds it here and fades it
  /// the rest of the way.
  static const double kMinWidth = 0.35;

  /// At this width, in viewBox units, a line is gone, and [weighted] says so.
  static const double kVanish = 0.02;

  /// How many times its own width a stroke must measure to look like a line.
  static const double kDotWidths = 2;

  /// The share of a line's draw its end takes to fade: long enough to be a fade,
  /// and over well before the draw is.
  static const double kEndFade = 0.35;

  // ── alpha ─────────────────────────────────────────────────────────────────

  /// Alpha of a line drawing itself **on**, when it is [local] of the way
  /// through, rising over the first [span] of the draw.
  ///
  /// Give it a progress that is linear in time, not an eased length, and the
  /// fade lasts as long as it says.
  static double emerge(double local, double span) {
    if (span <= 0) return 1;
    return Curves.easeInOut.transform((local / span).clamp(0.0, 1.0));
  }

  /// Alpha of a line drawing itself **off**, at time [t] since it set out,
  /// falling to nothing over the [span] that finishes at [end], or over all the
  /// time there is until then if that is less.
  ///
  /// All three are times. For [end], use the line's [dotHorizon]; if its
  /// progress is smoothstepped, map that through [unSmooth] first. A fade given
  /// as a share of smoothstepped progress lands where progress moves fastest,
  /// and a quarter of it can be over in two frames.
  static double dissolve(double t, double end, double span) {
    if (t >= end) return 0;
    if (span <= 0) return 1;
    final start = math.max(0.0, end - span);
    if (t <= start) return 1;
    return 1 - Curves.easeInOut.transform((t - start) / (end - start));
  }

  /// The progress at which a line of [fullLength], shrinking evenly to nothing,
  /// would start to look like a dot.
  ///
  /// Never before it is half gone: something drawn as a dot in the first place,
  /// such as a keyhole, should fade rather than be cut off as it sets out.
  static double dotHorizon(
    double fullLength, [
    double strokeWidth = kIconStrokeWidth,
  ]) {
    if (fullLength <= 0) return 0;
    final dot = math.min(kDotWidths * strokeWidth, fullLength * 0.5);
    return (1 - dot / fullLength).clamp(0.0, 1.0);
  }

  /// The inverse of smoothstep: the input that gives [y].
  static double unSmooth(double y) {
    final c = y.clamp(0.0, 1.0);
    return 0.5 - math.sin(math.asin(1 - 2 * c) / 3);
  }

  /// [dissolve] for a caller that knows only how far gone the line is, [prog],
  /// and not the time. The fade starts at [fadeStart] of the way, moved earlier
  /// to finish by the line's [dotHorizon].
  static double exitAlpha(
    double prog,
    double fadeStart,
    double fullLength, [
    double strokeWidth = kIconStrokeWidth,
  ]) {
    final end = dotHorizon(fullLength, strokeWidth);
    if (prog >= end) return 0;
    final span = 1 - fadeStart.clamp(0.0, 0.98);
    final start = math.max(0.0, end - span);
    if (prog <= start) return 1;
    return 1 - Curves.easeInOut.transform((prog - start) / (end - start));
  }

  /// A fade over the last part of an exit, from [start] to 1, that takes no
  /// account of the line. For effects with no line to ask about.
  static double fade(double prog, double start) {
    final s = start.clamp(0.0, 1.0);
    if (s >= 1) return 1;
    final u = ((prog - s) / (1 - s)).clamp(0.0, 1.0);
    if (u <= 0) return 1;
    return 1 - Curves.easeInOut.transform(u);
  }

  // ── weight ────────────────────────────────────────────────────────────────

  /// Weight of a leaving line: full until [start] of the way out, then easing to
  /// [floor]. It does not go on to nothing, which looks like a line starving
  /// rather than a pen lifting.
  static double out(double prog, double start, [double floor = kFloor]) {
    final s = start.clamp(0.0, 1.0);
    final f = floor.clamp(0.0, 1.0);
    if (s >= 1) return 1;
    final u = ((prog - s) / (1 - s)).clamp(0.0, 1.0);
    if (u <= 0) return 1;
    return 1 - (1 - f) * Curves.easeInOut.transform(u);
  }

  /// Weight of an arriving line: from [floor] to full over the first [end] of
  /// its draw, like a nib pressing down.
  static double into(double local, double end, [double floor = kFloor]) {
    final e = end.clamp(0.0, 1.0);
    final f = floor.clamp(0.0, 1.0);
    if (e <= 0) return 1;
    final u = (local / e).clamp(0.0, 1.0);
    return f + (1 - f) * Curves.easeOutCubic.transform(u);
  }

  /// Weight that keeps a line of [visibleLength] from looking like a dot, by
  /// thinning it in step with what is left.
  ///
  /// Measured against [fullLength] too, so something drawn as a dot keeps its
  /// weight while it is all there.
  static double lengthClamp(
    double visibleLength,
    double fullLength, [
    double strokeWidth = kIconStrokeWidth,
  ]) {
    if (visibleLength <= 0) return 0;
    final enough = math.min(kLengthRatio * strokeWidth, fullLength);
    if (enough <= 0) return 1;
    return (visibleLength / enough).clamp(0.0, 1.0);
  }

  /// The whole weight of a leaving line: [out] and [lengthClamp] together, or 1
  /// when [floor] is, since a line then keeps its weight whatever happens.
  static double exitWeight({
    required double prog,
    required double start,
    required double floor,
    required double visibleLength,
    required double fullLength,
    double strokeWidth = kIconStrokeWidth,
  }) {
    if (floor >= 1) return 1;
    return math.min(
      out(prog, start, floor),
      lengthClamp(visibleLength, fullLength, strokeWidth),
    );
  }

  /// The whole weight of an arriving line, in the same way.
  static double entryWeight({
    required double local,
    required double end,
    required double floor,
    required double drawnLength,
    required double fullLength,
    double strokeWidth = kIconStrokeWidth,
  }) {
    if (floor >= 1) return 1;
    return math.min(
      into(local, end, floor),
      lengthClamp(drawnLength, fullLength, strokeWidth),
    );
  }

  /// [base] with its width scaled by [factor] and its alpha by [alpha], or null
  /// when nothing is left to draw.
  ///
  /// The null is the point: a width of 0 would draw a hairline.
  static Paint? weighted(Paint base, double factor, {double alpha = 1}) {
    final f = factor.clamp(0.0, 1.0);
    final a = alpha.clamp(0.0, 1.0);
    if (a <= 0) return null;
    if (f >= 1 && a >= 1) return base;
    final width = base.strokeWidth * f;
    if (width <= kVanish) return null;
    final held = math.max(width, kMinWidth);
    final color = base.color;
    return Paint.from(base)
      ..strokeWidth = held
      ..color = color.withValues(alpha: color.a * a * (width / held));
  }
}
