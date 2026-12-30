/// @docImport 'morph_sequence.dart';
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../icon_canvas.dart';
import '../icon_controller.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../icon_image.dart';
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
  /// Under reduced motion it is called when the motion would have ended.
  ///
  /// An icon that cannot be loaded or read leaves the hero on the one it has. It
  /// is reported, and this is called all the same, so that a flow which waits for
  /// it goes on.
  final VoidCallback? onSettled;

  /// Played on the resting icon when [actionController] says so, without
  /// changing it: a lock that engages, say.
  final IconEffect? actionEffect;

  /// Plays and stops [actionEffect]. Asked to play while the hero is busy making
  /// its entrance or a morph, it does so as soon as it comes to rest.
  final IconicAnimatedIconController? actionController;

  /// Replaces the resting icon with a widget of your own. A morph still lands
  /// on the plain icon and hands over to it from there. Where it returns null,
  /// the icon rests as usual.
  final Widget? Function(String icon)? restBuilder;

  @override
  State<IconicMorphHero> createState() => _IconicMorphHeroState();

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
    properties
      ..add(DiagnosticsProperty<IconEffect>('intro', intro, defaultValue: null))
      ..add(DiagnosticsProperty<IconEffect>('idle', idle, defaultValue: null))
      ..add(
        DiagnosticsProperty<IconEffect>(
          'actionEffect',
          actionEffect,
          defaultValue: null,
        ),
      );
  }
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

/// What a hero is doing.
enum _Phase {
  /// Waiting for its first icon.
  waiting,

  /// Making its entrance.
  intro,

  /// Still, or idling.
  resting,

  /// Reacting to its controller.
  action,

  /// Bringing whatever it was doing to a close, to do something else.
  leaving,

  /// On its way to another icon.
  flying,
}

class _IconicMorphHeroState extends State<IconicMorphHero>
    with
        SingleTickerProviderStateMixin<IconicMorphHero>,
        IconRequests<IconicMorphHero>,
        MotionPreference<IconicMorphHero> {
  late final AnimationController _clock;
  late final EffectPlayer _player;

  _Phase _phase = _Phase.waiting;

  /// The icon at rest, or the one a morph set off from. Null until the first
  /// has loaded.
  IconGeometry? _geometry;
  late String _shown = widget.icon;

  /// The effect playing on it, if there is one.
  IconEffect? _effect;

  /// The morph under way, while [_Phase.flying].
  _Trip? _trip;

  /// Whether the action was asked for at a moment it could not be played.
  bool _called = false;

  /// Runs out when a motion that reduced motion skipped would have ended.
  Timer? _skipped;

  @override
  void initState() {
    super.initState();
    _clock = iconClock(this);
    _player = EffectPlayer(_clock);
    widget.actionController?.addListener(_onRemote);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_phase == _Phase.waiting) reloadIcons();
  }

  @override
  void motionPreferenceChanged() {
    switch (_phase) {
      case _Phase.waiting:
        break;
      case _Phase.resting:
        _rest();
      case _Phase.intro || _Phase.action:
        // What was cut short counts as over, for whoever waits for it.
        if (reducedMotion) _rest(signal: _phase == _Phase.intro);
      case _Phase.leaving:
        if (reducedMotion) _go();
      case _Phase.flying:
        if (reducedMotion) _land();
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
      if (!first) return _rest();
      final intro = widget.intro;
      if (intro == null) return _rest(signal: true);
      if (reducedMotion) return _rest(signal: true, after: intro.duration);
      _perform(intro, _Phase.intro, then: () => _rest(signal: true));
    }

    final ready = requestIcons(
      <String>[icon],
      (loaded) => show(loaded.single),
      whenBroken: _stay,
    );
    if (ready != null) show(ready.single);
  }

  /// The icon asked for cannot be had. There is nothing more to come, and nobody
  /// is to wait for it in vain.
  void _stay() => _signal(Duration.zero);

  @override
  void didUpdateWidget(IconicMorphHero old) {
    super.didUpdateWidget(old);
    if (old.actionController != widget.actionController) {
      old.actionController?.removeListener(_onRemote);
      widget.actionController?.addListener(_onRemote);
    }
    if (old.icon != widget.icon) {
      switch (_phase) {
        case _Phase.waiting:
          reloadIcons();
        case _Phase.flying:
          _reroute(_trip!);
        case _:
          _go();
      }
    } else if (_phase == _Phase.resting && _idle != _effect) {
      _leave(then: _rest);
    }
  }

  /// What the icon shown should be doing at rest. Nothing, where a widget of the
  /// user's own hides it.
  IconEffect? get _idle =>
      reducedMotion || widget.restBuilder?.call(_shown) != null
          ? null
          : widget.idleBuilder?.call(_shown) ?? widget.idle;

  // ── at rest ───────────────────────────────────────────────────────────────

  /// Comes to rest on the icon shown. With [signal] whoever is waiting for that
  /// is told, once the time [after] has gone by, unless another icon has been
  /// asked for meanwhile.
  void _rest({bool signal = false, Duration after = Duration.zero}) {
    setState(() {
      _phase = _Phase.resting;
      _trip = null;
      _effect = _idle;
    });
    final effect = _effect;
    effect == null ? _player.cancel() : _player.play(effect);
    if (widget.icon != _shown) return;
    if (signal) _signal(after);
    if (_called) _act();
  }

  void _signal(Duration after) {
    _skipped?.cancel();
    _skipped = null;
    void tell() => widget.onSettled?.call();
    if (after > Duration.zero) {
      _skipped = Timer(after, tell);
      return;
    }
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        // Told after the frame, so the listener is free to rebuild its parent.
        if (mounted) tell();
      })
      ..ensureVisualUpdate(); // which there may be no other reason for
  }

  /// Plays [effect] once on the icon shown, and [then] whatever follows.
  void _perform(IconEffect effect, _Phase phase, {required VoidCallback then}) {
    setState(() {
      _phase = phase;
      _effect = effect;
    });
    _player.play(effect, once: true, onEnd: then);
  }

  /// Brings whatever the icon is doing to a close, and [then] goes on.
  void _leave({required VoidCallback then}) {
    final effect = _effect;
    if (effect == null) return then();
    _phase = _Phase.leaving;
    _player.windDown(effect, then);
  }

  // ── reacting ──────────────────────────────────────────────────────────────

  void _onRemote() {
    if (!mounted) return;
    _called = !widget.actionController!.stopRequested;
    switch (_phase) {
      case _Phase.resting || _Phase.action when _called:
        _act();
      case _Phase.action || _Phase.leaving
          when !_called && widget.icon == _shown:
        _leave(then: _rest);
      case _:
        break; // It will be seen to when the hero comes to rest.
    }
  }

  void _act() {
    final action = widget.actionEffect;
    if (action == null || reducedMotion) {
      _called = false;
      return;
    }
    void perform() {
      _called = false;
      // Not an arrival, so nobody waiting for one is told when it is over.
      _perform(action, _Phase.action, then: _rest);
    }

    _phase == _Phase.action ? perform() : _leave(then: perform);
  }

  // ── going somewhere ───────────────────────────────────────────────────────

  /// Sets off for [IconicMorphHero.icon].
  void _go() {
    _skipped?.cancel();
    final icon = widget.icon;
    if (icon == _shown) {
      dropRequest(); // changed back before it had left
    } else {
      final ready = requestIcons(
        <String>[icon],
        (loaded) => _goTo(icon, loaded.single),
        whenBroken: _stay,
      );
      if (ready != null) return _goTo(icon, ready.single);
    }
    // The icon on screen carries on as it was until the next one is ready.
    if (_phase == _Phase.leaving) _leave(then: _rest);
  }

  void _goTo(String icon, IconGeometry geometry) {
    final plan = widget.plan;
    final back = widget.reverse;
    void appear({Duration after = Duration.zero}) {
      _geometry = geometry;
      _shown = icon;
      _rest(signal: true, after: after);
    }

    if (reducedMotion) return appear(after: plan.duration);
    final here = _geometry!;
    final MorphGeometry route;
    try {
      route =
          back
              ? MorphGeometry.build(geometry, here, plan)
              : MorphGeometry.build(here, geometry, plan);
    } on ArgumentError catch (error, stack) {
      reportBrokenIcons(<String>[_shown, icon], error, stack);
      return appear();
    }
    final trip = _Trip(icon, geometry, route, plan, back: back);
    _leave(
      then: () {
        _player.cancel();
        setState(() {
          _phase = _Phase.flying;
          _trip = trip;
          _effect = null;
        });
        _clock
          ..duration = plan.duration
          ..value = trip.start;
        _fly(back ? _clock.reverse() : _clock.forward(), _land);
      },
    );
  }

  void _fly(TickerFuture flight, VoidCallback then) =>
      unawaited(flight.then<void>((_) => then()));

  void _land() {
    final trip = _trip!;
    _geometry = trip.geometry;
    _shown = trip.icon;
    _arrive();
  }

  void _arrive() {
    _rest(signal: true);
    if (widget.icon != _shown) _go();
  }

  /// The icon changed in mid-air. Back where it came from, or on again after
  /// all, it turns round at once. For a third icon it makes for whichever end
  /// is nearer, and carries straight on from there.
  void _reroute(_Trip trip) {
    final barelyLeft = (_clock.value - trip.start).abs() < 0.5;
    final back =
        widget.icon == _shown || (widget.icon != trip.icon && barelyLeft);
    final target = back ? trip.start : trip.end;
    _fly(
      _clock.animateTo(
        target,
        duration: trip.plan.duration * (_clock.value - target).abs(),
        curve: Curves.easeOut,
      ),
      back ? _arrive : _land,
    );
  }

  @override
  void dispose() {
    widget.actionController?.removeListener(_onRemote);
    _skipped?.cancel();
    _player.cancel();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final geometry = _geometry;
    final trip = _trip;
    final effect = _effect;
    if (_phase == _Phase.resting) {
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
