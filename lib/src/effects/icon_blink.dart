import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../icon_contour.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';

/// An idle **blink**: the eyes of a face squash shut and reopen, then rest
/// open until the next one, so the glyph feels alive.
///
/// Eyes are found by shape, so it works on any face: a piece counts as an eye
/// when it is no taller than [eyeMaxHeight] and sits in the top [eyeRegion] of
/// the icon. Each closes about its own middle. An icon with nothing that looks
/// like an eye is simply drawn.
///
/// Between blinks nothing moves, and nothing runs either: see
/// [IconEffect.stillFrom].
class IconBlink extends IconEffect with IconEffectEquality {
  /// Blinks once per [duration].
  const IconBlink({
    this.duration = IconMotion.iconBlink,
    this.eyeMaxHeight = 3.0,
    this.eyeRegion = 0.55,
    this.blinkFraction = 0.12,
    this.minOpen = 0.06,
  });

  @override
  final Duration duration;

  /// The tallest a piece may be, in viewBox units, and still be an eye.
  final double eyeMaxHeight;

  /// The top share of the icon eyes are looked for in, 0..1.
  final double eyeRegion;

  /// The share of the cycle a blink takes. The eyes rest open for the rest.
  final double blinkFraction;

  /// How far open the lids stay at their most shut. A sliver, by default, so
  /// the closed eye still reads as a line.
  final double minOpen;

  @override
  List<Object?> get props => <Object?>[
    duration,
    eyeMaxHeight,
    eyeRegion,
    blinkFraction,
    minOpen,
  ];

  @override
  bool get loops => true;

  @override
  double get stillFrom => blinkFraction.clamp(0.02, 0.9);

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    final closing = t < stillFrom ? math.sin(math.pi * t / stillFrom) : 0.0;
    final open = 1 - (1 - minOpen) * closing;
    if (open > 0.999) return geom.paint(canvas, paint);

    final below = size.height * eyeRegion;
    geom.paintWithout(canvas, paint, (piece) => _isEye(piece, below));
    for (final piece in geom.pieces) {
      if (!_isEye(piece, below)) continue;
      final y = piece.centroid.dy;
      canvas.save();
      canvas.translate(0, y);
      canvas.scale(1, open);
      canvas.translate(0, -y);
      piece.paint(canvas, paint);
      canvas.restore();
    }
  }

  bool _isEye(IconPiece piece, double below) =>
      piece.bounds.height <= eyeMaxHeight && piece.centroid.dy <= below;
}
