import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';

import '../icon_animation_profile.dart';
import '../icon_canvas.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../playback.dart';
import 'morph_hero.dart';
import 'morph_plan.dart';

/// Morphs through a list of icons, resting on each.
///
/// ```dart
/// IconicMorphSequence([MorphIcons.user, MorphIcons.face, MorphIcons.lock])
/// ```
///
/// How each icon arrives and idles comes from [IconAnimations], unless
/// [planFor] or [idleBuilder] says otherwise. Under reduced motion it becomes a
/// calm slideshow.
class IconicMorphSequence extends StatefulWidget {
  /// Morphs through [icons], each the path of an SVG asset or SVG markup
  /// itself.
  const IconicMorphSequence(
    this.icons, {
    super.key,
    this.size,
    this.color,
    this.planFor,
    this.idleBuilder,
    this.intro,
    this.dwell = const Duration(milliseconds: 900),
    this.loop = true,
    this.autoplay = true,
    this.motionBlur = false,
    this.strokeWidth,
    this.semanticLabel,
  });

  /// The icons, in order.
  final List<String> icons;

  /// Width and height, in logical pixels, or null for the size the surrounding
  /// [IconTheme] sets: 24, unless something says otherwise.
  final double? size;

  /// The colour the icons are tinted. Null takes it from what surrounds them: the
  /// [IconTheme] or the [DefaultTextStyle], whichever is closer.
  final Color? color;

  /// How to morph into a given icon. Null asks [IconAnimations.planFor].
  final IconMorphPlan Function(String icon)? planFor;

  /// What a given icon does at rest. Null asks [IconAnimations.idleFor].
  final IconEffect? Function(String icon)? idleBuilder;

  /// How the first icon appears. Null asks [IconAnimations.introFor].
  final IconEffect? intro;

  /// How long to rest on each icon.
  final Duration dwell;

  /// Whether to go round again after the last icon, rather than stay on it.
  final bool loop;

  /// Whether to move on by itself. While false it holds the icon it is on.
  final bool autoplay;

  /// Whether the travelling line blurs with its speed.
  final bool motionBlur;

  /// Stroke width on a 24-unit box, or null for the width each SVG was drawn
  /// with.
  final double? strokeWidth;

  /// What a screen reader calls the icon.
  final String? semanticLabel;

  @override
  State<IconicMorphSequence> createState() => _IconicMorphSequenceState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    describeIcons(
      properties,
      <String, String?>{},
      size: size,
      color: color,
      strokeWidth: strokeWidth,
      label: semanticLabel,
    );
    properties
      ..add(IntProperty('icons', icons.length))
      ..add(DiagnosticsProperty<Duration>('dwell', dwell));
  }
}

class _IconicMorphSequenceState extends State<IconicMorphSequence>
    with
        SingleTickerProviderStateMixin<IconicMorphSequence>,
        IconRequests<IconicMorphSequence> {
  /// A copy, so that a list changed in place is noticed too.
  late List<String> _icons = List<String>.of(widget.icons);

  /// Icons that would not load, to be passed over until they do.
  final Set<String> _broken = <String>{};

  int _index = 0;
  Timer? _dwell;

  /// Moves on with the next frame. On a page that is covered by another there is
  /// none for it, and the sequence waits there until it can be seen again.
  late final Ticker _turn;

  /// The icon the hero is at rest on, or null until it says that it is.
  String? _reached;

  bool get _isResting => _icons.isNotEmpty && _icons[_index] == _reached;

  @override
  void initState() {
    super.initState();
    _turn = createTicker((_) {
      _turn.stop();
      _advance(_index);
    });
  }

  @override
  void didUpdateWidget(IconicMorphSequence old) {
    super.didUpdateWidget(old);
    final isOther = !listEquals(_icons, widget.icons);
    if (isOther) {
      // Stay on the icon that is showing if the new list still has it.
      final kept = _icons.isEmpty ? -1 : widget.icons.indexOf(_icons[_index]);
      _icons = List<String>.of(widget.icons);
      _index = math.max(kept, 0);
      _hold();
    }
    // A rebuild that changes nothing must not start the wait over. And unless it
    // is there already, the hero will say when it has reached the icon.
    if (_isResting &&
        (isOther ||
            old.dwell != widget.dwell ||
            old.loop != widget.loop ||
            old.autoplay != widget.autoplay)) {
      _schedule();
    }
  }

  @override
  void reloadIcons() => _broken.clear();

  void _onSettled(String icon) {
    _reached = icon;
    if (_isResting) _schedule(); // rather than about to be sent on already
    // The hero comes to rest for want of an icon, too. It has said so already;
    // what matters here is not to come back to it.
    unawaited(
      IconGeometry.load(icon).then<void>(
        (_) {},
        onError: (Object _) {
          _broken.add(icon);
        },
      ),
    );
  }

  void _hold() {
    _dwell?.cancel();
    _turn.stop();
    dropRequest();
  }

  void _schedule() {
    _hold();
    if (widget.autoplay && _icons.length > 1) {
      _dwell = Timer(widget.dwell, _turn.start);
    }
  }

  /// Moves to the icon that follows the one at [index], once it is there to be
  /// shown. One that cannot be is reported, and the one after it is next.
  void _advance(int index) {
    var next = index;
    do {
      if (++next == _icons.length) {
        if (!widget.loop) return;
        next = 0;
      }
      // All the way round, and nothing to show: perhaps the next time.
      if (next == _index) return _schedule();
    } while (_isBroken(_icons[next]));

    final ready = requestIcons(
      <String>[_icons[next]],
      (_) => _moveTo(next),
      whenBroken: () {
        _broken.add(_icons[next]);
        _advance(next);
      },
    );
    if (ready != null) _moveTo(next);
  }

  /// Whether [icon] is known not to load. It is asked for again then, without a
  /// word, for when its turn comes next: the network may be back by that time.
  bool _isBroken(String icon) {
    if (!_broken.contains(icon)) return false;
    unawaited(
      IconGeometry.load(
        icon,
      ).then<void>((_) => _broken.remove(icon), onError: (Object _) {}),
    );
    return true;
  }

  void _moveTo(int next) {
    setState(() => _index = next);
    // Given the same icon again, the hero has nowhere to go and nothing to say.
    if (_isResting) _schedule();
  }

  @override
  void dispose() {
    _dwell?.cancel();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isResting) _reached = null; // for this is where it is sent on
    if (_icons.isEmpty) {
      return SizedBox.square(dimension: widget.size ?? ambientSize(context));
    }
    final icon = _icons[_index];
    return IconicMorphHero(
      icon,
      size: widget.size,
      color: widget.color,
      plan: (widget.planFor ?? IconAnimations.planFor)(icon),
      intro: widget.intro ?? IconAnimations.introFor(icon),
      idleBuilder: widget.idleBuilder ?? IconAnimations.idleFor,
      motionBlur: widget.motionBlur,
      strokeWidth: widget.strokeWidth,
      semanticLabel: widget.semanticLabel,
      onSettled: () => _onSettled(icon),
    );
  }
}
