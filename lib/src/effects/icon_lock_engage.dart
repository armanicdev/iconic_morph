import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_contour.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';

/// A lock **engaging**: the icon swells and settles, bobs, and its keyhole
/// spins as if a mechanism had turned. Pair it with a medium haptic to confirm
/// that something is now locked.
///
/// The keyhole is found by size: any piece that fits inside [dotMaxExtent].
/// Without one it is just the clunk, which suits any icon.
class IconLockEngage extends IconEffect with IconEffectEquality {
  /// Engages once over [duration].
  const IconLockEngage({
    this.duration = IconMotion.iconSequence,
    this.spinTurns = 1.0,
    this.grow = 0.12,
    this.bob = 0.07,
    this.dotMaxExtent = 4.0,
  });

  @override
  final Duration duration;

  /// Turns the keyhole makes. Whole and half numbers land it upright.
  final double spinTurns;

  /// How much larger the icon gets mid-strike: 0.12 is 12%.
  final double grow;

  /// How far it bobs, as a share of its size.
  final double bob;

  /// The largest a piece may be, in viewBox units, and still be the keyhole.
  final double dotMaxExtent;

  @override
  List<Object?> get props => <Object?>[
    duration,
    spinTurns,
    grow,
    bob,
    dotMaxExtent,
  ];

  @override
  double get restValue => 1;

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    if (t <= 0 || t >= 1) return geom.paint(canvas, paint);
    final left = 1 - t;
    final scale = 1 + grow * math.sin(t * math.pi) * left;
    final dy = bob * size.height * math.sin(t * math.pi * 3) * left * left;
    final spin = spinTurns * 2 * math.pi * IconicEase.arrive.transform(t);

    final cx = size.width / 2, cy = size.height / 2;
    canvas.save();
    canvas.translate(cx, cy + dy);
    canvas.scale(scale);
    canvas.translate(-cx, -cy);
    for (final piece in geom.pieces) {
      if (!_isKeyhole(piece)) {
        piece.paint(canvas, paint);
        continue;
      }
      final c = piece.centroid;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(spin);
      canvas.translate(-c.dx, -c.dy);
      piece.paint(canvas, paint);
      canvas.restore();
    }
    canvas.restore();
  }

  bool _isKeyhole(IconPiece piece) => piece.bounds.longestSide <= dotMaxExtent;
}
