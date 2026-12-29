import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../icon_animation_profile.dart';
import '../icon_canvas.dart';
import '../icon_effect.dart';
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
}

class _IconicMorphSequenceState extends State<IconicMorphSequence> {
  int _index = 0;
  bool _resting = false;
  Timer? _dwell;

  @override
  void didUpdateWidget(IconicMorphSequence old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.icons, widget.icons)) {
      // Stay on the icon that is showing if the new list still has it.
      final kept =
          _index < old.icons.length
              ? widget.icons.indexOf(old.icons[_index])
              : -1;
      if (kept < 0) _resting = false; // the hero is about to go somewhere
      _index = kept < 0 ? 0 : kept;
    }
    // Whatever changed may have been what was holding it, or moving it on.
    if (_resting) _schedule();
  }

  void _onSettled() {
    _resting = true;
    _schedule();
  }

  void _schedule() {
    _dwell?.cancel();
    if (!widget.autoplay || widget.icons.length < 2) return;
    if (!widget.loop && _index >= widget.icons.length - 1) return;
    _dwell = Timer(widget.dwell, () {
      setState(() {
        _resting = false;
        _index = (_index + 1) % widget.icons.length;
      });
    });
  }

  @override
  void dispose() {
    _dwell?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.icons.isEmpty) {
      return SizedBox.square(dimension: widget.size ?? ambientSize(context));
    }
    final icon = widget.icons[_index];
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
      onSettled: _onSettled,
    );
  }
}
