/// @docImport 'morph_sequence.dart';
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../icon_canvas.dart';
import '../icon_controller.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../icon_image.dart';
import '../motion.dart';
import '../playback.dart';
import 'icon_morph.dart';
import 'morph_geometry.dart';
import 'morph_plan.dart';

/// An icon that morphs whenever you give it a different one.
///
/// ```dart
/// IconicMorphHero(isOpen ? 'assets/icons/close.svg' : 'assets/icons/menu.svg')
/// ```
///
/// It can make an entrance ([intro]), stay alive at rest ([idle]) and react
/// without changing ([actionEffect]). All of it happens in one element that is
/// never rebuilt from scratch, so it can sit in the frame of an app while the
/// pages beneath it come and go, and carry from one step to the next.
///
/// Change [icon] back in the middle of a morph and the morph turns round on the
/// spot. Change it to something else again and it makes for the nearer of the
/// two, then carries straight on. Under reduced motion each icon is simply
/// shown.
class IconicMorphHero extends StatefulWidget {
  /// Shows [icon], the path of an SVG asset or SVG markup itself.
  const IconicMorphHero(
    this.icon, {
    super.key,
    this.plan = const IconMorphPlan(),
    this.reverse = false,
    this.size,
    this.color,
    this.intro,
    this.idle,
    this.idleBuilder,
    this.semanticLabel,
    this.motionBlur = false,
    this.strokeWidth,
    this.onSettled,
    this.actionEffect,
    this.actionController,
    this.restBuilder,
  });

  /// The icon to show. Change it to morph.
  final String icon;

  /// How to morph into [icon]. Read when [icon] changes.
  final IconMorphPlan plan;

  /// Whether [plan] describes the opposite trip, from [icon] back to the one on
  /// screen, to be played in reverse. For a back button: the way out is then
  /// exactly the way in, rewound. Read when [icon] changes.
  final bool reverse;

  /// Width and height, in logical pixels, or null for the size the surrounding
  /// [IconTheme] sets: 24, unless something says otherwise.
  final double? size;

  /// The colour the icon is tinted. Null takes it from what surrounds it: the
  /// [IconTheme] or the [DefaultTextStyle], whichever is closer.
  final Color? color;

  /// Played once, when the first icon appears.
  final IconEffect? intro;

  /// Played while the icon rests. Usually one that loops.
  final IconEffect? idle;

  /// Chooses the resting effect icon by icon, so that a face can blink while a
  /// lock sways. Where it returns null, [idle] applies.
  final IconEffect? Function(String icon)? idleBuilder;

  /// What a screen reader calls the icon.
  final String? semanticLabel;

  /// Whether the travelling line blurs with its speed.
  final bool motionBlur;

  /// Stroke width on a 24-unit box, or null for the width each SVG was drawn
  /// with.
  final double? strokeWidth;

  /// Called each time the hero comes to rest on [icon]: after its first
  /// appearance, and after each morph. Not for an icon it only passed through.
  final VoidCallback? onSettled;

  /// Played on the resting icon when [actionController] says so, without
  /// changing it: a lock that engages, say.
  final IconEffect? actionEffect;

  /// Plays [actionEffect].
  final IconicAnimatedIconController? actionController;

  /// Replaces the resting icon with a widget of your own. A morph still lands
  /// on the plain icon and hands over to it from there. Where it returns null,
  /// the icon rests as usual.
  final Widget? Function(String icon)? restBuilder;

  @override
  State<IconicMorphHero> createState() => _IconicMorphHeroState();
}

/// A morph under way.
final class _Trip {
  _Trip(this.icon, this.geometry, this.route, this.plan, {required this.back});

  /// Where it is going.
  final String icon;
  final IconGeometry geometry;

  final MorphGeometry route;
  final IconMorphPlan plan;

  /// Whether the route was drawn from the far end, and so is flown from 1 to 0.
  final bool back;

  double get start => back ? 1 : 0;
  double get end => back ? 0 : 1;
}

class _IconicMorphHeroState extends State<IconicMorphHero>
    with
        SingleTickerProviderStateMixin<IconicMorphHero>,
        IconRequests<IconicMorphHero> {
  late final AnimationController _clock;
  late final EffectPlayer _player;
  bool _reduced = false;

  /// The icon at rest, or the one a morph set off from. Null until the first
  /// has loaded.
  IconGeometry? _geometry;
  late String _shown;

  /// The morph under way, if there is one.
  _Trip? _trip;

  /// The effect playing on the icon, and whether it is one that must end before
  /// the icon counts as resting.
  IconEffect? _effect;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(vsync: this);
    _player = EffectPlayer(_clock);
    _shown = widget.icon;
    widget.actionController?.addListener(_onAction);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final was = _reduced;
    _reduced = IconMotion.reduced(context);
    if (_geometry == null) {
      reloadIcons();
    } else if (was != _reduced) {
      final trip = _trip;
      trip != null && _reduced ? _land(trip) : _rest(signal: false);
    }
  }

  @override
  void reloadIcons() {
    if (_trip != null) return; // it has all it needs, and lands on the new one
    final icon = widget.icon;
    void show(IconGeometry geometry) {
      final first = _geometry == null;
      _geometry = geometry;
      _shown = icon;
      final intro = widget.intro;
      if (first && intro != null && !_reduced) {
        _act(intro, then: () => _rest(signal: true));
      } else {
        _rest(signal: first);
      }
    }

    final ready = requestIcons(<String>[icon], (loaded) => show(loaded.single));
    if (ready != null) show(ready.single);
  }

  @override
  void didUpdateWidget(IconicMorphHero old) {
    super.didUpdateWidget(old);
    if (old.actionController != widget.actionController) {
      old.actionController?.removeListener(_onAction);
      widget.actionController?.addListener(_onAction);
    }
    if (_geometry == null) {
      if (old.icon != widget.icon) reloadIcons();
      return;
    }
    if (old.icon != widget.icon) {
      _trip == null ? _go() : _reroute(_trip!);
    } else if (_trip == null && !_busy && _idle != _effect) {
      _rest(signal: false);
    }
  }

  IconEffect? get _idle =>
      _reduced ? null : widget.idleBuilder?.call(_shown) ?? widget.idle;

  /// Comes to rest on the icon shown.
  void _rest({required bool signal}) {
    setState(() {
      _trip = null;
      _busy = false;
      _effect = _idle;
    });
    final effect = _effect;
    effect == null ? _player.cancel() : _player.play(effect);
    if (!signal) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Told after the frame, so the listener is free to rebuild its parent.
      if (mounted) widget.onSettled?.call();
    });
  }

  /// Plays [effect] once on the icon shown, and [then] whatever follows.
  void _act(IconEffect effect, {required VoidCallback then}) {
    setState(() {
      _effect = effect;
      _busy = true;
    });
    if (effect.loops) {
      // Never ends by itself; give it the one cycle it was asked for.
      _clock.duration = effect.duration;
      unawaited(_clock.forward(from: 0).then<void>((_) => then()));
    } else {
      _player.play(effect, onEnd: then);
    }
  }

  void _onAction() {
    final action = widget.actionEffect;
    if (!mounted ||
        action == null ||
        _reduced ||
        _busy ||
        _trip != null ||
        _geometry == null ||
        widget.actionController!.stopRequested) {
      return;
    }
    // Not an arrival, so nobody waiting for one is told.
    _act(action, then: () => _rest(signal: false));
  }

  /// Sets off for [IconicMorphHero.icon].
  void _go() {
    final icon = widget.icon;
    final plan = widget.plan;
    final back = widget.reverse;
    if (icon == _shown) return; // changed back before the other had loaded
    void leave(IconGeometry geometry) {
      if (icon != widget.icon) return;
      if (_reduced) {
        _geometry = geometry;
        _shown = icon;
        return _rest(signal: true);
      }
      final here = _geometry!;
      final trip = _Trip(
        icon,
        geometry,
        back
            ? MorphGeometry.build(geometry, here, plan)
            : MorphGeometry.build(here, geometry, plan),
        plan,
        back: back,
      );
      _player.cancel();
      setState(() {
        _trip = trip;
        _busy = false;
        _effect = null;
      });
      _clock.duration = plan.duration;
      final play = back ? _clock.reverse(from: 1) : _clock.forward(from: 0);
      unawaited(play.then<void>((_) => _land(trip)));
    }

    // The icon on screen carries on as it was until the next one is ready.
    final ready = requestIcons(<String>[
      icon,
    ], (loaded) => leave(loaded.single));
    if (ready != null) leave(ready.single);
  }

  void _land(_Trip trip) {
    _geometry = trip.geometry;
    _shown = trip.icon;
    _trip = null;
    widget.icon == _shown ? _rest(signal: true) : _go();
  }

  /// The icon changed in mid-air. Back where it came from, or on again after
  /// all, it turns round at once. For a third icon it makes for whichever end
  /// is nearer, and carries straight on from there.
  void _reroute(_Trip trip) {
    final barelyLeft = (_clock.value - trip.start).abs() < 0.5;
    final back =
        widget.icon == _shown || (widget.icon != trip.icon && barelyLeft);
    final target = back ? trip.start : trip.end;
    final play = _clock.animateTo(
      target,
      duration: trip.plan.duration * (_clock.value - target).abs(),
      curve: Curves.easeOut,
    );
    unawaited(play.then<void>((_) => back ? _return() : _land(trip)));
  }

  void _return() {
    _trip = null;
    widget.icon == _shown ? _rest(signal: true) : _go();
  }

  @override
  void dispose() {
    widget.actionController?.removeListener(_onAction);
    _player.cancel();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final geometry = _geometry;
    final trip = _trip;
    final effect = _effect;
    if (geometry != null && trip == null && !_busy) {
      final own = widget.restBuilder?.call(_shown);
      if (own != null) return own;
    }
    final color = widget.color ?? ambientInk(context);
    return iconCanvas(
      context,
      size: widget.size,
      label: widget.semanticLabel,
      painter:
          geometry == null
              ? null
              : trip != null
              ? IconicMorphPainter(
                geom: trip.route,
                plan: trip.plan,
                color: color,
                progress: _clock,
                reverse: trip.back,
                strokeWidth: widget.strokeWidth,
                motionBlur: widget.motionBlur,
              )
              : effect != null
              ? IconEffectPainter(
                effect: effect,
                geom: geometry,
                color: color,
                progress: _clock,
                strokeWidth: widget.strokeWidth,
              )
              : StillIconPainter(
                geometry: geometry,
                color: color,
                strokeWidth: widget.strokeWidth,
              ),
    );
  }
}
