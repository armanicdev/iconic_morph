import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';
import '../projection_3d.dart';

/// A true 3D turn whose lines keep a **constant width**.
///
/// Turning an already-drawn icon, as `Transform(Matrix4.rotationY(…))` does,
/// foreshortens the stroke along with the shape until it thins to nothing
/// edge-on. This turns the icon's geometry in depth and strokes the result, so
/// the shape narrows to a sliver while the line keeps its weight: a real object
/// turning, drawn crisply. A filled silhouette shows a hair of thickness as it
/// passes edge-on, for the same reason.
class IconSpin3D extends IconEffect with IconEffectEquality {
  /// Turns from [fromAngle] to [toAngle] over [duration].
  const IconSpin3D({
    this.duration = IconMotion.iconSpin,
    this.curve = IconicEase.glide,
    this.fromAngle = 0,
    this.toAngle = 2 * math.pi,
    this.axis = Spin3DAxis.vertical,
    this.perspective = 0.0022,
    this.depthFade = false,
    this.depthFadeFloor = 0.22,
    this.fadeIn = false,
    this.loops = false,
    this.autoReverse = false,
    this.restValue = 0,
  });

  /// One full turn that lands facing forward: a tap to confirm, an unlock.
  const IconSpin3D.unlock({
    Duration duration = IconMotion.iconSpin,
    double perspective = 0.0026,
  }) : this(duration: duration, perspective: perspective);

  /// An entrance: the icon swings in from just past edge-on and lies flat,
  /// fading up as it arrives.
  const IconSpin3D.flipIn({
    Duration duration = IconMotion.iconFlipIn,
    Curve curve = IconicEase.arrive,
    Spin3DAxis axis = Spin3DAxis.vertical,
    double perspective = 0.0028,
  }) : this(
         duration: duration,
         curve: curve,
         fromAngle: Projector3D.kEdgeOnEntryAngle,
         toAngle: 0,
         axis: axis,
         perspective: perspective,
         fadeIn: true,
         restValue: 1,
       );

  /// An ambient tilt: a slow swing of [tilt] radians either way that catches a
  /// little depth and keeps the icon alive. Keep it small; about 9° by default.
  const IconSpin3D.idleTilt({
    Duration duration = IconMotion.iconIdleTilt,
    double tilt = 0.16,
    Spin3DAxis axis = Spin3DAxis.vertical,
    double perspective = 0.003,
  }) : this(
         duration: duration,
         curve: Curves.easeInOut,
         fromAngle: -tilt,
         toAngle: tilt,
         axis: axis,
         perspective: perspective,
         loops: true,
         autoReverse: true,
         restValue: 0.5,
       );

  @override
  final Duration duration;

  /// How the turn accelerates.
  final Curve curve;

  /// Where the turn starts, in radians. 0 faces forward.
  final double fromAngle;

  /// Where it ends, in radians.
  final double toAngle;

  /// The axis the icon turns about.
  final Spin3DAxis axis;

  /// Perspective strength; see [Projector3D.perspective].
  final double perspective;

  /// Whether the icon dims as it turns away.
  final bool depthFade;

  /// The faintest [depthFade] lets it get, reached exactly edge-on.
  final double depthFadeFloor;

  /// Whether the icon fades up from nothing over the turn.
  final bool fadeIn;

  @override
  final bool loops;

  @override
  final bool autoReverse;

  @override
  final double restValue;

  @override
  bool get endsAtRest => (math.cos(toAngle) - 1).abs() < 1e-6;

  @override
  List<Object?> get props => <Object?>[
    duration,
    curve,
    fromAngle,
    toAngle,
    axis,
    perspective,
    depthFade,
    depthFadeFloor,
    fadeIn,
    loops,
    autoReverse,
    restValue,
  ];

  /// Where a viewBox point lands once the icon has turned by [angle].
  @visibleForTesting
  Offset projectPoint(Offset p, double angle, double center) => Projector3D(
    perspective: perspective,
    axis: axis,
  ).project(p, angle, center);

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    final e = curve.transform(t);
    final angle = fromAngle + (toAngle - fromAngle) * e;
    // 1 facing forward, 0 edge-on, whichever axis it turns about.
    final facing = math.cos(angle).abs();

    var alpha = 1.0;
    if (depthFade) alpha *= depthFadeFloor + (1 - depthFadeFloor) * facing;
    if (fadeIn) alpha *= Curves.easeOut.transform(e.clamp(0.0, 1.0));

    final away = 1 - facing;
    geom.paintThrough(
      canvas,
      Projector3D(
        perspective: perspective,
        axis: axis,
      ).viewAt(angle, size.width / 2),
      paint,
      alpha: alpha,
      edge: paint.strokeWidth * 0.4 * away * away,
    );
  }
}
