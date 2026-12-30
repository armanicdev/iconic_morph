import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_contour.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../ink.dart';
import '../motion.dart';

/// A **verify pulse**: a comet of light runs the length of the icon's own lines
/// and leaves, as if the icon were being energized or authenticated.
///
/// It follows the drawing itself, up a shackle and round a lock's body, so it
/// looks nothing like a sheen sliding across. The light swells in and dies away
/// over the run, and the plain icon is left at either end.
class IconTrace extends IconEffect with IconEffectEquality {
  /// Runs one pulse over [duration].
  const IconTrace({
    this.duration = IconMotion.iconTrace,
    this.curve = IconicEase.glide,
    this.tailFraction = 0.34,
    this.intensity = 0.95,
    this.glow = const Color(0xFFFFFFFF),
    this.loops = false,
  });

  /// A slow pulse that keeps coming round, for an icon that should look alive.
  const IconTrace.idle({
    Duration duration = IconMotion.shimmerSweep,
    double tailFraction = 0.3,
    double intensity = 0.8,
    Color glow = const Color(0xFFFFFFFF),
  }) : this(
         duration: duration,
         tailFraction: tailFraction,
         intensity: intensity,
         glow: glow,
         loops: true,
       );

  @override
  final Duration duration;

  /// How the comet accelerates along the icon.
  final Curve curve;

  /// Length of the comet, as a fraction of the icon's total line.
  final double tailFraction;

  /// How far the head of the comet moves from the icon's colour to [glow],
  /// 0..1.
  final double intensity;

  /// What the comet burns toward. White by default.
  ///
  /// An icon that is already about this colour has nowhere to brighten to, so
  /// the rest of it dims for the length of the run instead and the comet still
  /// stands out.
  final Color glow;

  @override
  final bool loops;

  @override
  List<Object?> get props => <Object?>[
    duration,
    curve,
    tailFraction,
    intensity,
    glow,
    loops,
  ];

  /// How many bands of rising brightness to build the comet from, for an icon
  /// drawn at [scale] pixels to the unit. Steps too small to see on a 24 px icon
  /// would show at ten times that.
  static int _bandsAt(double scale) => (6 + 2 * scale).round().clamp(7, 18);

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    final strength = math.sin(math.pi * t);
    final total = geom.totalLength;
    if (strength <= 0.001 || total <= 0) return geom.paint(canvas, paint);

    final ink = paint.color;
    final headroom = math.max(
      (ink.r - glow.r).abs(),
      math.max((ink.g - glow.g).abs(), (ink.b - glow.b).abs()),
    );
    // 0 when the glow can carry the pulse alone, 1 when it cannot at all.
    final dimming = (1 - headroom / 0.45).clamp(0.0, 1.0);
    final dimmed = 1 - 0.65 * dimming * strength;
    if (ink.a >= 1 && dimmed >= 1) {
      return _paint(canvas, geom, t, strength, 1, paint);
    }
    // Something translucent is in it, and the comet is to take the place of the
    // line it runs along, rather than to lie over it.
    drawAsOne(canvas, size.width, ink, (solid) {
      paint.color = solid;
      _paint(canvas, geom, t, strength, dimmed, paint);
    });
    paint.color = ink;
  }

  void _paint(
    Canvas canvas,
    IconGeometry geom,
    double t,
    double strength,
    double dimmed,
    Paint paint,
  ) {
    geom.paint(canvas, paint, alpha: dimmed);

    final ink = paint.color;
    final total = geom.totalLength;
    final tail = math.max(0.0001, total * tailFraction.clamp(0.0, 1.0));
    // It runs on past the end by its own length, so it leaves rather than stops.
    final head = curve.at(t) * (total + tail);
    // Each band is brighter than the last by the same amount, brightness rising
    // with the square of the way up the tail. They meet square end to square
    // end, which keeps the joints from showing as beads.
    final bands = _bandsAt(canvas.getTransform()[0].abs());
    for (var k = 0; k < bands; k++) {
      final from = head - tail * (1 - math.sqrt(k / bands));
      final to = head - tail * (1 - math.sqrt((k + 1) / bands));
      final up = (k + 1) / bands;
      final lit = intensity * strength * up;
      paint.color = Color.from(
        alpha: ink.a,
        red: ink.r + (glow.r - ink.r) * lit,
        green: ink.g + (glow.g - ink.g) * lit,
        blue: ink.b + (glow.b - ink.b) * lit,
        colorSpace: ink.colorSpace,
      );
      final leading = k == bands - 1;
      _stroke(
        canvas,
        geom,
        from,
        leading ? to : to + 0.05, // a hair of overlap hides the seam
        paint,
        dimmed + (1 - dimmed) * up,
        leading ? paint.strokeCap : StrokeCap.butt,
      );
    }
    paint.color = ink;
  }

  /// Strokes the icon's line from [from] to [to], counted across all its
  /// contours as if they were one.
  static void _stroke(
    Canvas canvas,
    IconGeometry geom,
    double from,
    double to,
    Paint paint,
    double alpha,
    StrokeCap cap,
  ) {
    if (to <= 0 || from >= geom.totalLength) return;
    Path? shape;
    var start = 0.0;
    for (final piece in geom.pieces) {
      if (start >= to) break;
      for (final c in piece.contours) {
        final end = start + c.length;
        if (to > start && from < end) {
          c.curve.appendRange(
            shape ??= scratchPath(),
            from - start,
            to - start,
          );
        }
        start = end;
      }
      // Lines of one ink wait to go down together; anything else is drawn as it
      // comes, with its own weight and opacity.
      if (shape == null || geom.isPlainLines) continue;
      _ink(canvas, shape, paint, piece, alpha, cap);
      shape = null;
    }
    if (shape != null) {
      _ink(canvas, shape, paint, geom.pieces.first, alpha, cap);
    }
  }

  static void _ink(
    Canvas canvas,
    Path shape,
    Paint paint,
    IconPiece piece,
    double alpha,
    StrokeCap cap,
  ) {
    // Over the light half of a duotone icon it may well lie on something darker
    // than itself, which it is not to wipe out.
    if (alpha < 1 && piece.opacity >= 1) paint.blendMode = BlendMode.src;
    drawInk(
      canvas,
      shape,
      paint,
      style: PaintingStyle.stroke,
      alpha: alpha * piece.opacity,
      // Along the edge of a silhouette a full-weight line would spill outside.
      width: paint.strokeWidth * (piece.isFill ? 0.5 : piece.ink.weight),
      cap: cap,
    );
    paint.blendMode = BlendMode.srcOver;
  }
}
