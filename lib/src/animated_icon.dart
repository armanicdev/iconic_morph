import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'icon_canvas.dart';
import 'icon_controller.dart';
import 'icon_effect.dart';
import 'icon_geometry.dart';
import 'playback.dart';

/// An icon that plays an [IconEffect]: a 3D spin, a draw-on, a breathe.
///
/// ```dart
/// IconicAnimatedIcon('assets/icons/lock.svg', effect: const IconSpin3D())
/// ```
///
/// Only the icon's own layer repaints as it plays; no widget rebuilds. Under
/// the system's reduced-motion setting it shows the effect's settled frame
/// instead of playing.
class IconicAnimatedIcon extends StatefulWidget {
  /// Plays [effect] on [asset], which is the path of an SVG asset or SVG markup
  /// itself.
  const IconicAnimatedIcon(
    this.asset, {
    super.key,
    required this.effect,
    this.size,
    this.color,
    this.controller,
    this.autoplay = true,
    this.timeScale = 1,
    this.strokeWidth,
    this.semanticLabel,
    this.onEnd,
  }) : assert(timeScale > 0, 'timeScale is how many times slower to play');

  /// The icon: the path of an SVG asset, or SVG markup itself.
  final String asset;

  /// What to play. Handing over a different effect plays the new one, unless
  /// [autoplay] is off and nothing is playing; one that is equal to the last
  /// changes nothing.
  final IconEffect effect;

  /// Width and height, in logical pixels, or null for the size the surrounding
  /// [IconTheme] sets: 24, unless something says otherwise.
  final double? size;

  /// The colour the icon is tinted. Null takes it from what surrounds it: the
  /// [IconTheme] or the [DefaultTextStyle], whichever is closer.
  final Color? color;

  /// Plays and stops the effect from outside.
  final IconicAnimatedIconController? controller;

  /// Whether to play as soon as the icon is ready. Otherwise it waits at rest
  /// for [controller].
  final bool autoplay;

  /// How many times slower than real time to play: 1 is normal speed, 6 is six
  /// times slower.
  final double timeScale;

  /// Stroke width on a 24-unit box, or null for the width the SVG was drawn
  /// with.
  final double? strokeWidth;

  /// What a screen reader calls the icon.
  final String? semanticLabel;

  /// Called each time a play reaches its end. Never for a looping effect, nor
  /// for a play that was stopped or started over. Under reduced motion it is
  /// called when the play would have ended.
  final VoidCallback? onEnd;

  @override
  State<IconicAnimatedIcon> createState() => _IconicAnimatedIconState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    describeIcons(
      properties,
      <String, String?>{'asset': asset},
      size: size,
      color: color,
      strokeWidth: strokeWidth,
      label: semanticLabel,
    );
    properties.add(DiagnosticsProperty<IconEffect>('effect', effect));
  }
}

class _IconicAnimatedIconState extends State<IconicAnimatedIcon>
    with
        SingleTickerProviderStateMixin<IconicAnimatedIcon>,
        IconRequests<IconicAnimatedIcon>,
        MotionPreference<IconicAnimatedIcon>,
        IconPlayback<IconicAnimatedIcon> {
  IconGeometry? _geometry;

  /// What the icon on screen does. An effect that comes with a new icon waits
  /// for it, and leaves this one to the old.
  late IconEffect _effect = widget.effect;

  late final EffectPlayer _player = EffectPlayer(clock);

  @override
  Duration get clockDuration => _effect.duration * widget.timeScale;
  @override
  bool get playsAtOnce => widget.autoplay;
  @override
  bool get playsOn => _effect.loops;
  @override
  bool get isReady => _geometry != null;
  @override
  IconicAnimatedIconController? remoteOf(IconicAnimatedIcon widget) =>
      widget.controller;

  @override
  void start() =>
      _player.play(_effect, timeScale: widget.timeScale, onEnd: ended);
  @override
  void rest() => _player.rest(_effect);
  @override
  void finish() => _player.finish(_effect);
  @override
  void windDown() => _player.windDown(_effect, () {});
  @override
  bool get isMoving => _player.isPlaying;
  @override
  void ended() {
    if (isSettled) widget.onEnd?.call();
  }

  @override
  void initState() {
    super.initState();
    reloadIcons();
  }

  @override
  void reloadIcons() {
    final ready = requestIcons(<String>[widget.asset], (loaded) {
      setState(() => _take(loaded.single));
      settle();
    });
    if (ready == null) return;
    _take(ready.single);
    settle();
  }

  void _take(IconGeometry geometry) {
    _geometry = geometry;
    _effect = widget.effect;
  }

  @override
  void didUpdateWidget(IconicAnimatedIcon old) {
    super.didUpdateWidget(old);
    if (old.asset != widget.asset) {
      unsettle();
      reloadIcons();
      return;
    }
    if (!isSettled) return;
    if (old.effect != widget.effect) {
      _effect = widget.effect;
      playInstead();
    } else if (old.timeScale != widget.timeScale && playsOn && isPlaying) {
      // It never comes round to pick the new speed up by itself.
      _player.retime(_effect, widget.timeScale);
    }
  }

  @override
  void dispose() {
    _player.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final geometry = _geometry;
    return iconCanvas(
      context,
      size: widget.size,
      label: widget.semanticLabel,
      painter:
          geometry == null
              ? null
              : IconEffectPainter(
                effect: _effect,
                geom: geometry,
                color: widget.color ?? ambientInk(context),
                progress: clock,
                strokeWidth: widget.strokeWidth,
              ),
    );
  }
}
