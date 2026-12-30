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
  /// for a play that was stopped or started over. Under reduced motion, or where
  /// the icon cannot be loaded, it is called when the play would have ended.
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

  /// What the icon on screen does. A new effect waits until this one has been
  /// brought to a close, and one that comes with a new icon until that is there.
  late IconEffect _effect = widget.effect;

  late final EffectPlayer _player = EffectPlayer(clock);

  @override
  List<String> iconsOf(IconicAnimatedIcon widget) => <String>[widget.asset];
  @override
  IconicAnimatedIconController? remoteOf(IconicAnimatedIcon widget) =>
      widget.controller;
  @override
  bool autoplayOf(IconicAnimatedIcon widget) => widget.autoplay;
  @override
  VoidCallback? get onEnd => widget.onEnd;
  @override
  Duration get clockDuration => _effect.duration * widget.timeScale;
  @override
  bool get playsOn => _effect.loops;
  @override
  bool get isMoving => _player.isPlaying;

  @override
  bool take(List<IconGeometry>? icons) {
    _geometry = icons?.single;
    _effect = widget.effect;
    return _geometry != null;
  }

  /// Whether another effect has been asked for than the one on screen.
  bool get _isOutdated => isSettled && _effect != widget.effect;

  @override
  double get toGo => _isOutdated ? 1 : super.toGo; // it has yet to begin

  void _adopt() {
    if (_isOutdated) setState(() => _effect = widget.effect);
  }

  @override
  void start() {
    void go() {
      _adopt();
      _player.play(_effect, timeScale: widget.timeScale, onEnd: ended);
    }

    // Told to play in one breath with it, the one before has not been seen to set
    // off, and there is nothing to bring to a close.
    _isOutdated && !isFresh
        ? _player.windDown(_effect, () => isSettled ? go() : null)
        : go();
  }

  @override
  void rest() {
    _adopt();
    _player.rest(_effect);
  }

  @override
  void finish() {
    _adopt();
    _player.finish(_effect);
  }

  @override
  void windDown() => _player.windDown(_effect, rest);

  @override
  void changed(IconicAnimatedIcon old) {
    if (old.effect != widget.effect) {
      // Taken back before the one on screen was brought to a close, it goes on
      // with that.
      _player.isWindingDown && !_isOutdated && isPlaying && !isFresh
          ? _player.resume(_effect, timeScale: widget.timeScale, onEnd: ended)
          : playInstead();
    } else if (old.timeScale != widget.timeScale &&
        playsOn &&
        isMoving &&
        isPlaying &&
        !_isOutdated) {
      // It never comes round to pick the new speed up by itself.
      _player.retime(_effect, widget.timeScale);
    } else {
      super.changed(old);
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
