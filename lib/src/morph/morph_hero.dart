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

  /// Played once, when an icon appears where there was none: the first, as a
  /// rule.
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

  /// Called once for each [icon] it is given, when it has come to rest on it:
  /// after its first appearance, and after each morph. Not for an icon it only
  /// passed through. Under reduced motion it is called when the motion would have
  /// ended.
  ///
  /// An icon that cannot be loaded or read is reported, and nothing is shown in
  /// its place. This is called all the same, so that a flow which waits for it
  /// goes on.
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
  /// Without an icon, for that is still on its way.
  waiting,

  /// Without one because it cannot be had.
  blank,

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
  bool _started = false;

  /// The icon at rest, or the one a morph set off from.
  IconGeometry? _geometry;
  late String _shown = widget.icon;

  /// How to get to [IconicMorphHero.icon], as it was said when that changed.
  late IconMorphPlan _plan = widget.plan;
  late bool _back = widget.reverse;

  /// The effect playing on the icon, if there is one.
  IconEffect? _effect;

  /// What it is to do at rest, and whether that has yet to be asked.
  IconEffect? _idle;
  bool _asksIdle = true;

  /// Whether a widget of the user's own stands in for the icon at rest.
  bool _isCovered = false;

  /// The morph under way, while [_Phase.flying].
  _Trip? _trip;

  /// Whether nobody has been told yet that the icon shown has arrived.
  bool _untold = false;

  /// Whether an action has been asked for that has not begun.
  bool _called = false;

  /// Whether one was since the last frame, and so in one breath with a new icon to
  /// play it on, or a new action to play, if there is one by the next.
  bool _calledJustNow = false;

  /// Whether there may be a newer version of the icon a morph is bound for.
  bool _outdated = false;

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
    if (_started) return;
    _started = true;
    reloadIcons();
  }

  @override
  void didUpdateWidget(IconicMorphHero old) {
    super.didUpdateWidget(old);
    if (old.actionController != widget.actionController) {
      old.actionController?.removeListener(_onRemote);
      widget.actionController?.addListener(_onRemote);
    }
    _asksIdle = true;
    final isOther = old.icon != widget.icon;
    if (_calledJustNow &&
        (isOther || old.actionEffect != widget.actionEffect)) {
      _called = true; // for it was meant for that
    }
    if (!isOther) {
      if (_called && _isFree) _act();
      return;
    }
    _plan = widget.plan;
    _back = widget.reverse;
    switch (_phase) {
      case _Phase.waiting || _Phase.blank:
        reloadIcons();
      case _Phase.flying:
        _reroute(_trip!);
      case _:
        _go();
    }
  }

  @override
  void reloadIcons() {
    if (_trip != null) {
      _outdated = true; // until it has landed
      return;
    }
    // Where there is an icon already, this is after a newer version of it.
    final isFirst = _geometry == null;
    final icon = isFirst ? widget.icon : _shown;
    if (isFirst) _phase = _Phase.waiting;
    void show(IconGeometry geometry) {
      _geometry = geometry;
      _shown = icon;
      if (!isFirst) return _rest();
      _untold = true;
      final intro = widget.intro;
      if (intro == null) return _rest();
      if (reducedMotion) return _rest(after: intro.duration);
      _perform(intro, _Phase.intro);
    }

    final ready = requestIcons(
      <String>[icon],
      (loaded) => show(loaded.single),
      whenBroken: () => _lose(icon),
    );
    if (ready != null) show(ready.single);
  }

  /// Shows nothing, for [icon] cannot be had. There is nothing more to come, and
  /// whoever waits for it is not to wait in vain.
  void _lose(String icon) {
    _player.cancel();
    setState(() {
      _phase = _Phase.blank;
      _geometry = null;
      _effect = null;
      _shown = icon;
      _untold = true;
    });
    if (widget.icon != icon) return reloadIcons();
    _called = false; // there is nothing to play it on
    _report();
  }

  @override
  void motionPreferenceChanged() {
    switch (_phase) {
      case _Phase.waiting || _Phase.blank:
        break;
      case _Phase.resting:
        _rest();
      // What is cut short counts as over, for whoever waits for it.
      case _Phase.intro || _Phase.action || _Phase.leaving when reducedMotion:
        _rest();
      case _Phase.flying when reducedMotion:
        _land();
      case _:
        break;
    }
  }

  // ── at rest ───────────────────────────────────────────────────────────────

  /// Comes to rest on the icon shown, and sees to whatever has been asked of it
  /// meanwhile. An arrival is told of once the time [after] has gone by.
  void _rest({Duration after = Duration.zero}) {
    _player.cancel();
    setState(() {
      _phase = _Phase.resting;
      _trip = null;
      _effect = null;
      _asksIdle = true;
    });
    if (_outdated) {
      _outdated = false;
      return reloadIcons();
    }
    widget.icon == _shown ? _attend(after: after) : _go();
  }

  /// Sees to whatever is left to do on the icon asked for, once it is at rest.
  void _attend({Duration after = Duration.zero}) {
    _report(after: after);
    if (_called) _act();
  }

  /// Sees to it that whoever waits for the hero to come to rest is told.
  void _report({Duration after = Duration.zero}) {
    _skipped?.cancel();
    _skipped = null;
    if (!_untold) return;
    if (after > Duration.zero) {
      _skipped = Timer(after, _tell);
      return;
    }
    // After the frame, so the listener is free to rebuild its parent.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _tell())
      ..ensureVisualUpdate(); // which there may be no other reason for
  }

  void _tell() {
    // Off again by now, it has not come to rest at all.
    if (!mounted || !_untold || _trip != null || widget.icon != _shown) return;
    _untold = false;
    widget.onSettled?.call();
  }

  /// Follows a build that found another [_idle] than the effect playing.
  ///
  /// It is only known then, for the builders it comes from may look at whatever
  /// is around them.
  void _followIdle() {
    if (!mounted || _phase != _Phase.resting || _idle == _effect) return;
    if (_effect != null) {
      // Out of sight, there is nothing to bring to a close.
      return _isCovered ? _rest() : _leave(then: _rest);
    }
    setState(() => _effect = _idle);
    _player.play(_effect!);
  }

  /// Plays [effect] once on the icon shown, which then comes to rest.
  void _perform(IconEffect effect, _Phase phase) {
    setState(() {
      _phase = phase;
      _effect = effect;
    });
    _player.play(effect, once: true, onEnd: _rest);
  }

  /// Brings whatever the icon is doing to a close, and [then] goes on.
  void _leave({required VoidCallback then}) {
    final effect = _effect;
    if (effect == null) return then();
    _phase = _Phase.leaving;
    _player.windDown(effect, then);
  }

  // ── reacting ──────────────────────────────────────────────────────────────

  /// Whether it can react on the spot. Otherwise that waits until it has come to
  /// rest on the icon asked for.
  bool get _isFree =>
      widget.icon == _shown &&
      (_phase == _Phase.resting || _phase == _Phase.action);

  void _onRemote() {
    if (!mounted) return;
    _calledJustNow = !widget.actionController!.stopRequested;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _calledJustNow = false)
      ..ensureVisualUpdate(); // or it would be remembered until there is one
    _called = _calledJustNow && _phase != _Phase.blank;
    if (_called) {
      if (_isFree) _act();
    } else if (_phase == _Phase.action) {
      _leave(then: _rest);
    }
  }

  void _act() {
    if (widget.actionEffect == null || reducedMotion) {
      _called = false;
      return;
    }
    void perform() {
      final action = widget.actionEffect;
      if (!_called || action == null) return _rest(); // called off meanwhile
      _called = false;
      _perform(action, _Phase.action);
    }

    _phase == _Phase.action ? perform() : _leave(then: perform);
  }

  // ── going somewhere ───────────────────────────────────────────────────────

  /// Sets off for [IconicMorphHero.icon], once that is there.
  void _go() {
    final icon = widget.icon;
    if (icon == _shown) {
      dropRequest(); // changed back before it had left
      _untold = true;
      if (_phase == _Phase.resting) return _attend();
    } else {
      final ready = requestIcons(
        <String>[icon],
        (loaded) => _goTo(icon, loaded.single),
        whenBroken: () => _lose(icon),
      );
      if (ready != null) return _goTo(icon, ready.single);
    }
    // The icon on screen carries on as it was until the next one is ready.
    if (_phase == _Phase.leaving) _leave(then: _rest);
  }

  void _goTo(String icon, IconGeometry geometry) {
    final plan = _plan, back = _back;
    void appear({Duration after = Duration.zero}) {
      _geometry = geometry;
      _shown = icon;
      _untold = true;
      _rest(after: after);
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
    final trip = _trip;
    if (trip == null) return; // it has been brought down already
    _geometry = trip.geometry;
    _shown = trip.icon;
    _arrive();
  }

  void _arrive() {
    if (_trip == null) return;
    _untold = true;
    _rest();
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
      _isCovered = own != null;
      if (own != null || reducedMotion) {
        _idle = null; // nobody would see it
      } else if (_asksIdle) {
        _idle = widget.idleBuilder?.call(_shown) ?? widget.idle;
      }
      _asksIdle = false;
      if (_idle != effect) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _followIdle());
      }
      if (own != null) return iconLabel(widget.semanticLabel, own);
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
