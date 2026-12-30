/// @docImport 'morph/icon_morph.dart';
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'easing.dart';
import 'icon_canvas.dart';
import 'icon_geometry.dart';
import 'ink.dart';
import 'motion.dart';
import 'playback.dart';

/// How an icon looks part way through a blur swap: how opaque it is, how sharp
/// (1 is crisp, 0 fully out of focus), and its scale about its centre.
typedef BlurSwapPose = ({double alpha, double focus, double scale});

/// The timing of a blur swap, on a clock from 0 to 1.
///
/// The old icon is gone by 55%, and the new one starts at 25%, so there is
/// never an empty frame and never two crisp icons. Focus leaves the old one
/// slowly and then all at once, the way an eye's does, and the new one springs
/// up to size without overshooting.
///
/// [IconicBlurSwap] keeps this beat. It is here for anything else that should
/// keep it too, such as a control that paints its own symbols.
abstract final class BlurSwapFrame {
  /// The old icon at time [t]. [shrink] is how much of its size it loses on the
  /// way out.
  static BlurSwapPose out(double t, {double shrink = 0.2}) {
    final k = Curves.easeInCubic.at((t / 0.55).clamp(0.0, 1.0));
    return (alpha: 1 - k, focus: 1 - k, scale: 1 - shrink * k);
  }

  /// The new icon at time [t]. [shrink] is how much short of its size it
  /// starts.
  static BlurSwapPose inn(double t, {double shrink = 0.2}) {
    final w = ((t - 0.25) / 0.75).clamp(0.0, 1.0);
    final k = IconicEase.arrive.at(w);
    final s = IconicEase.snap.at(w);
    return (alpha: k, focus: k, scale: 1 - shrink * (1 - s));
  }
}

/// Swaps one icon for another through a **blur**: the old one slips out of
/// focus and away as the new one sharpens and springs up in its place.
///
/// For a control whose two states have nothing to do with each other, such as
/// copy and copied. A path morph would draw a shape in between that means
/// nothing, and a plain cross-fade shows two ghosts; this reads as one control
/// changing its mind.
///
/// ```dart
/// IconicBlurSwap(copied ? 'assets/icons/check.svg' : 'assets/icons/copy.svg')
/// ```
///
/// Change [icon] to swap. Changing it again part way carries on from whatever
/// is on screen, however blurred. Under reduced motion the new icon is simply
/// shown.
class IconicBlurSwap extends StatefulWidget {
  /// Shows [icon], the path of an SVG asset or SVG markup itself.
  const IconicBlurSwap(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth,
    this.duration = IconMotion.iconSwap,
    this.blur = 2.4,
    this.shrink = 0.2,
    this.semanticLabel,
    this.onEnd,
  }) : assert(blur >= 0, 'blur is a sigma, in viewBox units'),
       assert(shrink >= 0 && shrink < 1, 'shrink is a share of the size');

  /// The icon to show. Change it to swap.
  final String icon;

  /// Width and height, in logical pixels, or null for the size the surrounding
  /// [IconTheme] sets: 24, unless something says otherwise.
  final double? size;

  /// The colour the icon is tinted. Null takes it from what surrounds it: the
  /// [IconTheme] or the [DefaultTextStyle], whichever is closer.
  final Color? color;

  /// Stroke width on a 24-unit box, or null for the width the SVG was drawn
  /// with.
  final double? strokeWidth;

  /// How long a swap takes.
  final Duration duration;

  /// How far out of focus an icon gets, as a sigma in viewBox units.
  final double blur;

  /// How much of its size the old icon loses on the way out, and the new one
  /// gains on the way in. 0 leaves only the blur.
  final double shrink;

  /// What a screen reader calls the icon.
  final String? semanticLabel;

  /// Called when a swap finishes, though not one another swap cut short. Under
  /// reduced motion it is called when the swap would have finished.
  final VoidCallback? onEnd;

  @override
  State<IconicBlurSwap> createState() => _IconicBlurSwapState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    describeIcons(
      properties,
      <String, String?>{'icon': icon},
      size: size,
      color: color,
      strokeWidth: strokeWidth,
      label: semanticLabel,
    );
  }
}

/// An icon on its way out, and how it looked when it was told to go.
typedef _Leaving = ({IconGeometry icon, BlurSwapPose from});

class _IconicBlurSwapState extends State<IconicBlurSwap>
    with
        SingleTickerProviderStateMixin<IconicBlurSwap>,
        IconRequests<IconicBlurSwap>,
        MotionPreference<IconicBlurSwap> {
  static const BlurSwapPose _crisp = (alpha: 1.0, focus: 1.0, scale: 1.0);

  late final AnimationController _clock;

  /// The icon last swapped to, and what there is of it: nothing, if it cannot be
  /// had.
  String? _shown;
  IconGeometry? _here;

  List<_Leaving> _leaving = const <_Leaving>[];

  /// Runs out when a swap that reduced motion skipped would have.
  Timer? _skipped;

  @override
  void initState() {
    super.initState();
    _clock = iconClock(this, duration: widget.duration, value: 1);
    reloadIcons();
  }

  @override
  void motionPreferenceChanged() {
    if (reducedMotion && _clock.isAnimating) _skip(left: 1 - _clock.value);
  }

  @override
  void didUpdateWidget(IconicBlurSwap old) {
    super.didUpdateWidget(old);
    _clock.duration = widget.duration;
    if (old.icon != widget.icon) reloadIcons();
  }

  @override
  void reloadIcons() {
    // Nothing leaves until there is something to take its place.
    final icon = widget.icon;
    final ready = requestIcons(
      <String>[icon],
      (loaded) => setState(() => _show(icon, loaded.single)),
      whenBroken: () => setState(() => _show(icon, null)),
    );
    if (ready != null) _show(icon, ready.single);
  }

  /// Swaps to [next], or to nothing at all if [icon] cannot be had.
  void _show(String icon, IconGeometry? next) {
    final here = _here;
    // The same icon again is a newer version of it, and not a swap.
    final swaps = _shown != null && icon != _shown;
    _here = next;
    _shown = icon;
    if (!swaps) return;
    _skipped?.cancel();
    if (reducedMotion) return _skip();

    final t = _clock.value;
    _leaving = <_Leaving>[
      for (final gone in _leaving)
        if (_fading(gone.from, t).alpha > 0.02)
          (icon: gone.icon, from: _fading(gone.from, t)),
      if (here != null)
        (
          icon: here,
          from: t >= 1 ? _crisp : BlurSwapFrame.inn(t, shrink: widget.shrink),
        ),
    ];
    unawaited(
      _clock.forward(from: 0).then<void>((_) {
        setState(() => _leaving = const <_Leaving>[]);
        widget.onEnd?.call();
      }),
    );
  }

  /// Shows where a swap ends, and says that it has ended when it would have:
  /// [left] is how much of it was still to come.
  void _skip({double left = 1}) {
    setState(() => _leaving = const <_Leaving>[]);
    _clock.value = 1;
    _skipped = Timer(widget.duration * left, () => widget.onEnd?.call());
  }

  BlurSwapPose _fading(BlurSwapPose from, double t) =>
      _compose(from, BlurSwapFrame.out(t, shrink: widget.shrink));

  static BlurSwapPose _compose(BlurSwapPose a, BlurSwapPose b) => (
    alpha: a.alpha * b.alpha,
    focus: a.focus * b.focus,
    scale: a.scale * b.scale,
  );

  @override
  void dispose() {
    _skipped?.cancel();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => iconCanvas(
    context,
    size: widget.size,
    label: widget.semanticLabel,
    painter: _BlurSwapPainter(
      here: _here,
      leaving: _leaving,
      clock: _clock,
      color: widget.color ?? ambientInk(context),
      strokeWidth: widget.strokeWidth,
      blur: widget.blur,
      shrink: widget.shrink,
    ),
  );
}

class _BlurSwapPainter extends CustomPainter {
  _BlurSwapPainter({
    required this.here,
    required this.leaving,
    required this.clock,
    required this.color,
    required this.strokeWidth,
    required this.blur,
    required this.shrink,
  }) : super(repaint: clock);

  final IconGeometry? here;
  final List<_Leaving> leaving;
  final Animation<double> clock;
  final Color color;
  final double? strokeWidth;
  final double blur;
  final double shrink;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final out = BlurSwapFrame.out(t, shrink: shrink);
    for (final gone in leaving) {
      _paint(
        canvas,
        size,
        gone.icon,
        _IconicBlurSwapState._compose(gone.from, out),
      );
    }
    final icon = here;
    if (icon == null) return;
    _paint(
      canvas,
      size,
      icon,
      leaving.isEmpty
          ? _IconicBlurSwapState._crisp
          : BlurSwapFrame.inn(t, shrink: shrink),
    );
  }

  void _paint(Canvas canvas, Size size, IconGeometry icon, BlurSwapPose pose) {
    if (pose.alpha <= 0) return;
    final pen = icon.pen(color, strokeWidth)
      ..maskFilter = blurOf(
        blur * (1 - pose.focus),
        pose.scale * size.shortestSide / icon.viewBox,
      );
    final c = icon.viewBox / 2;
    canvas.save();
    layOnBox(canvas, size, icon.viewBox);
    canvas.translate(c, c);
    canvas.scale(pose.scale);
    canvas.translate(-c, -c);
    icon.paint(canvas, pen, alpha: pose.alpha);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BlurSwapPainter old) =>
      !identical(old.here, here) ||
      !identical(old.leaving, leaving) ||
      old.color != color ||
      old.strokeWidth != strokeWidth ||
      old.blur != blur ||
      old.shrink != shrink;
}
