import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';
import '../projection_3d.dart';
import '../stroke_taper.dart';

/// A press **knock** in three overlapping beats: a small detail of the icon
/// drains away, the body makes a full turn in depth, and the detail draws
/// itself back as the body lands.
///
/// The detail always sweeps the same way, out and in, so it reads as one line
/// passing through rather than a back-and-forth.
class IconDetailSpin extends IconEffect with IconEffectEquality {
  /// Knocks once over [duration].
  const IconDetailSpin({
    this.duration = IconMotion.iconPress,
    this.turns = 1,
    this.axis = Spin3DAxis.vertical,
    this.perspective = 0.0026,
    this.accentIndices,
  });

  @override
  final Duration duration;

  /// Turns the body makes. Whole numbers land it facing forward.
  final double turns;

  /// The axis the body turns about.
  final Spin3DAxis axis;

  /// Perspective strength; see [Projector3D.perspective].
  final double perspective;

  /// Which [IconGeometry.pieces] are the detail. Null picks the shortest one,
  /// such as the smile in a house.
  final Set<int>? accentIndices;

  @override
  List<Object?> get props => <Object?>[
    duration,
    turns,
    axis,
    perspective,
    accentIndices == null,
    ...?accentIndices?.toList()?..sort(),
  ];

  // The overlaps are the hand-offs: the body starts turning as the detail
  // finishes leaving, and the detail starts back as the body finishes.
  static const double _outEnd = 0.30;
  static const double _spinStart = 0.18;
  static const double _spinEnd = 0.82;
  static const double _inStart = 0.70;

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    if (t <= 0 || t >= 1) return geom.paint(canvas, paint);
    final chosen = accentIndices;
    // An icon of a single piece has no detail to spare: it just turns.
    final shortest =
        chosen == null && geom.pieces.length > 1 ? _shortest(geom) : -1;
    bool isAccent(int i) => chosen?.contains(i) ?? i == shortest;

    // Quick to wind up, long to settle: snappier than a symmetric ease at the
    // length of a press.
    final spin = ((t - _spinStart) / (_spinEnd - _spinStart)).clamp(0.0, 1.0);
    final angle =
        turns * 2 * math.pi * Curves.easeInOutCubicEmphasized.transform(spin);
    geom.paintThrough(
      canvas,
      Projector3D(
        perspective: perspective,
        axis: axis,
      ).viewAt(angle, size.width / 2),
      paint,
      skip: isAccent,
    );

    final double from, to, alpha;
    if (t <= _outEnd) {
      // Drains from its start toward its end. It moves on the very first frame,
      // which is what makes the press feel answered.
      final local = t / _outEnd;
      from = IconicEase.arrive.transform(local);
      to = 1;
      alpha = StrokeTaper.emerge(1 - local, StrokeTaper.kEndFade);
    } else if (t >= _inStart) {
      final local = (t - _inStart) / (1 - _inStart);
      from = 0;
      to = IconicEase.arrive.transform(local);
      alpha = StrokeTaper.emerge(local, StrokeTaper.kEndFade);
    } else {
      return;
    }
    for (var i = 0; i < geom.pieces.length; i++) {
      if (isAccent(i)) {
        geom.pieces[i].paintRange(canvas, paint, from, to, alpha: alpha);
      }
    }
  }

  static int _shortest(IconGeometry geom) {
    var best = 0;
    for (var i = 1; i < geom.pieces.length; i++) {
      if (geom.pieces[i].length < geom.pieces[best].length) best = i;
    }
    return best;
  }
}
