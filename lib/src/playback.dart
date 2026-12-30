// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'icon_controller.dart';
import 'icon_effect.dart';
import 'icon_geometry.dart';
import 'motion.dart';

/// Gets a widget the geometry of the icons it shows, and keeps answers that
/// arrive late from landing on a widget that has moved on.
mixin IconRequests<W extends StatefulWidget> on State<W> {
  int _ticket = 0;

  /// The geometry of [icons] if all of it is ready now. Otherwise null, and
  /// [whenReady] gets it once it is, unless the widget has left the tree or
  /// asked for something else by then.
  ///
  /// An icon that cannot be loaded or read is reported the way a missing image
  /// is, and simply does not show. [whenBroken] is told.
  List<IconGeometry>? requestIcons(
    List<String> icons,
    ValueChanged<List<IconGeometry>> whenReady, {
    VoidCallback? whenBroken,
  }) {
    final ticket = ++_ticket;
    try {
      final ready = <IconGeometry>[];
      for (final icon in icons) {
        final geometry = IconGeometry.peek(icon);
        if (geometry == null) break;
        ready.add(geometry);
      }
      if (ready.length == icons.length) return ready;
    } on FormatException catch (error, stack) {
      reportIcons(icons, error, stack);
      whenBroken?.call();
      return null;
    }
    Future.wait(<Future<IconGeometry>>[
      for (final icon in icons) IconGeometry.load(icon),
    ]).then(
      (loaded) {
        if (mounted && ticket == _ticket) whenReady(loaded);
      },
      onError: (Object error, StackTrace stack) {
        if (!mounted || ticket != _ticket) return;
        reportIcons(icons, error, stack);
        whenBroken?.call();
      },
    );
    return null;
  }

  /// Forgets what was asked for, if it is still on its way.
  void dropRequest() => _ticket++;

  /// Says what went wrong with [icons], the way Flutter says it of an image.
  static void reportIcons(List<String> icons, Object error, StackTrace stack) {
    String name(String icon) {
      final line = icon.trim().replaceAll(RegExp(r'\s+'), ' ');
      return line.length > 80 ? '${line.substring(0, 80)}…' : line;
    }

    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'iconic_morph',
        context: ErrorDescription(
          'while showing ${icons.map((i) => '"${name(i)}"').join(' and ')}',
        ),
      ),
    );
  }

  /// Asks for the icons again; see [reassemble].
  void reloadIcons();

  /// Hot reload may have brought new versions of the SVGs themselves.
  @override
  void reassemble() {
    super.reassemble();
    IconGeometry.evict();
    reloadIcons();
  }
}

/// Keeps a widget told of whether the system asks for reduced motion, which can
/// change while the app is open.
mixin MotionPreference<W extends StatefulWidget> on State<W> {
  late final _AccessibilityWatch _watch = _AccessibilityWatch(_check);
  bool? _reduced;

  /// Whether the system asks for reduced motion.
  bool get reducedMotion => _reduced ?? false;

  /// Called when that changes while the widget is there.
  void motionPreferenceChanged();

  void _check() {
    final before = _reduced;
    _reduced = IconMotion.reduced(context);
    if (before != null && before != _reduced) motionPreferenceChanged();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _check();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(_watch);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_watch);
    super.dispose();
  }
}

/// [MediaQuery] does not pass on every flag there is, so this listens for them.
final class _AccessibilityWatch with WidgetsBindingObserver {
  _AccessibilityWatch(this._onChange);

  final VoidCallback _onChange;

  @override
  void didChangeAccessibilityFeatures() => _onChange();
}

/// The clock of an animated icon.
///
/// It leaves reduced motion to the widgets, which know what to show instead. A
/// controller of its own accord would only play the same thing twenty times
/// faster.
AnimationController iconClock(
  TickerProvider vsync, {
  Duration? duration,
  double value = 0,
}) => AnimationController(
  vsync: vsync,
  duration: duration,
  value: value,
  animationBehavior: AnimationBehavior.preserve,
);

/// Runs a widget's clock on behalf of everything an animated icon answers to:
/// autoplay, a remote control, the reduced-motion setting, and geometry that
/// may still be on its way.
///
/// The widget says what starting, resting and finishing look like; this decides
/// when each of them happens, once, for all of them.
mixin IconPlayback<W extends StatefulWidget>
    on SingleTickerProviderStateMixin<W>, MotionPreference<W> {
  /// The clock. Made with the state rather than on first use: a ticker created
  /// for the first time while a widget is being disposed throws.
  late final AnimationController clock;

  bool _settled = false;
  bool _started = false;

  /// A command that came in before there was anything to play it on.
  bool? _pending;

  /// Whether the last command was to play.
  bool _wanted = false;

  /// Runs out when a play that reduced motion skipped would have.
  Timer? _skipped;

  /// The duration of one play.
  Duration get clockDuration;

  /// Whether to play as soon as there is something to play.
  bool get playsAtOnce;

  /// Whether a play goes on until it is stopped.
  bool get playsOn => false;

  /// Whether anything is moving, or only pausing between two beats.
  bool get isMoving => clock.isAnimating;

  /// Whether a play is under way, rather than over or being wound down.
  bool get isPlaying => _wanted && (isMoving || _skipped != null);

  /// Whether something outside holds the clock, so that there is no playing it.
  bool get isHeld => false;

  /// The remote control, if the widget was given one.
  IconicAnimatedIconController? remoteOf(W widget);

  /// Whether the geometry has arrived.
  bool get isReady;

  /// Whether the icon asked for is the one that shows, playing or at rest.
  bool get isSettled => _settled;

  /// Plays from the beginning.
  void start();

  /// Shows the frame the icon waits on before it plays.
  void rest();

  /// Shows the frame a play ends on.
  void finish();

  /// Brings the icon back from wherever it is to the frame it waits on.
  void windDown();

  /// Called when a play reaches its end undisturbed.
  void ended();

  @override
  void initState() {
    super.initState();
    clock = iconClock(this, duration: clockDuration);
    remoteOf(widget)?.addListener(_onRemote);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _started = true;
    settle();
  }

  @override
  void didUpdateWidget(W oldWidget) {
    super.didUpdateWidget(oldWidget);
    clock.duration = clockDuration;
    final before = remoteOf(oldWidget), now = remoteOf(widget);
    if (!identical(before, now)) {
      before?.removeListener(_onRemote);
      now?.addListener(_onRemote);
    }
  }

  @override
  void dispose() {
    remoteOf(widget)?.removeListener(_onRemote);
    _skipped?.cancel();
    clock.dispose();
    super.dispose();
  }

  /// Settles a newly shown icon: plays it, or holds it at rest. Does nothing
  /// until the geometry is there, and nothing the second time round.
  void settle() {
    if (_settled || !_started || !isReady) return;
    _settled = true;
    _wanted = _pending ?? playsAtOnce;
    _pending = null;
    _wanted && !isHeld ? play() : rest();
  }

  /// Forgets that the icon has settled, because it is about to show another.
  void unsettle() {
    _settled = false;
    _unskip();
  }

  /// Follows a change of what there is to play: plays it where something was
  /// playing or it plays by itself, and otherwise waits to be told.
  void playInstead() {
    if (isPlaying || playsAtOnce) return play();
    _wanted = false;
    rest();
  }

  /// Plays from the beginning, or under reduced motion shows where that ends.
  void play() {
    if (isHeld) return;
    _wanted = true;
    _unskip();
    reducedMotion ? skip() : start();
  }

  /// Shows where a play ends, and says that it has ended when it would have.
  ///
  /// Not at once: an icon told to go the other way each time it arrives would
  /// change with every frame, and flash at the very people who asked for calm.
  void skip() {
    _unskip();
    finish();
    if (playsOn) return;
    _skipped = Timer(clockDuration, () {
      _skipped = null;
      ended();
    });
  }

  void _unskip() {
    _skipped?.cancel();
    _skipped = null;
  }

  @override
  void motionPreferenceChanged() {
    if (!_settled || isHeld) return;
    if (!reducedMotion) {
      if (playsOn && _wanted) start();
    } else if (isMoving || playsOn) {
      _wanted ? skip() : rest();
    }
  }

  void _onRemote() {
    if (!mounted) return;
    final wanted = !remoteOf(widget)!.stopRequested;
    if (!_settled) {
      _pending = wanted;
      return;
    }
    if (wanted) return play();
    _wanted = false;
    _unskip();
    if (isHeld) return;
    reducedMotion ? rest() : windDown();
  }
}

/// The part of [IconPlayback] a morph adds: a clock that runs from one icon to
/// the other and back, and can be turned round on the way.
mixin TwoWayPlayback<W extends StatefulWidget> on IconPlayback<W> {
  /// Whether the widget wants the morph played from its far end.
  bool get runsBackwards;

  /// Whether the widget stands for a state, and so shows the icon that state
  /// ends on to begin with, and only moves when the state changes.
  bool get isToggle;

  /// Where something outside is holding the clock, if it is.
  double? get scrub;

  @override
  bool get isHeld => scrub != null;

  /// Whether the play on screen set off from the far end. Its easing is
  /// mirrored to suit, so it launches and settles the right way round.
  ///
  /// Kept apart from [runsBackwards] because a play turned round in mid-air
  /// must go on being drawn as it was: to mirror it there would jump.
  bool get mirrored => _mirrored;
  bool _mirrored = false;

  void _setOff() {
    if (_mirrored != runsBackwards) {
      setState(() => _mirrored = runsBackwards);
    }
  }

  @override
  void start() {
    _setOff();
    _whenDone(runsBackwards ? clock.reverse(from: 1) : clock.forward(from: 0));
  }

  @override
  void rest() {
    _setOff();
    clock.value = runsBackwards != isToggle ? 1 : 0;
  }

  @override
  void finish() {
    _setOff();
    clock.value = runsBackwards ? 0 : 1;
  }

  @override
  void windDown() => unawaited(_turnTo(runsBackwards != isToggle));

  /// Follows a change of [runsBackwards]: a fresh play from an end, and from
  /// anywhere else the play on screen run back the way it came.
  void turnRound() {
    if (!isSettled) return;
    if (isHeld) return _setOff();
    if (!isToggle && !playsAtOnce && !isPlaying) return rest();
    _wanted = true;
    if (reducedMotion) return skip();
    clock.value == (runsBackwards ? 1 : 0)
        ? start()
        : _whenDone(_turnTo(!runsBackwards));
  }

  /// Follows a change of [scrub] from [before]. Let go of, the morph carries on
  /// from where it was held: to its end if it plays by itself, and otherwise
  /// back to where it waits.
  void scrubbed(double? before) {
    if (isHeld) {
      _unskip();
      return clock.stop();
    }
    if (before == null || !isSettled) return;
    clock.value = before;
    if (reducedMotion) {
      playsAtOnce ? skip() : rest();
    } else {
      playsAtOnce ? _whenDone(_turnTo(!runsBackwards)) : windDown();
    }
  }

  /// Runs the clock from wherever it is to its far end, or back to its near
  /// one, in proportion to how far that is and easing to a stop.
  TickerFuture _turnTo(bool farEnd) {
    final target = farEnd ? 1.0 : 0.0;
    return clock.animateTo(
      target,
      duration: clockDuration * (clock.value - target).abs(),
      curve: Curves.easeOut,
    );
  }

  void _whenDone(TickerFuture play) =>
      unawaited(play.then<void>((_) => ended()));
}

/// Plays an [IconEffect] on an animation controller, and never lets it jump:
/// a loop sets off from the pose the icon rests in, and is brought back to it.
final class EffectPlayer {
  /// Plays on [_clock].
  EffectPlayer(this._clock);

  final AnimationController _clock;
  Timer? _pause;

  /// The longest [windDown] takes. Any longer and what waits for it would feel
  /// late; much shorter and it would be the jump it is there to avoid.
  static const Duration _hurry = Duration(milliseconds: 120);

  /// Plays [effect] from the start, [timeScale] times slower than it asks.
  /// [onEnd] runs when a play that ends does so undisturbed. A loop does not,
  /// unless it is only to go round [once].
  void play(
    IconEffect effect, {
    double timeScale = 1,
    bool once = false,
    VoidCallback? onEnd,
  }) {
    cancel();
    final cycle = effect.duration * timeScale;
    _clock.value = effect.loops && effect.autoReverse ? effect.restValue : 0;
    if (!effect.loops || once) {
      _visit(
        effect.loops && effect.autoReverse
            ? <double>[1, 0, effect.restValue]
            : const <double>[1],
        cycle,
        onEnd,
      );
    } else {
      _goRound(effect, cycle);
    }
  }

  /// Changes the speed of [effect], which is looping, without missing a beat.
  void retime(IconEffect effect, double timeScale) {
    final cycle = effect.duration * timeScale;
    _pause == null ? _goRound(effect, cycle) : _wait(effect, cycle);
  }

  void _goRound(IconEffect effect, Duration cycle) {
    if (effect.autoReverse || effect.stillFrom >= 1) {
      unawaited(_clock.repeat(reverse: effect.autoReverse, period: cycle));
    } else {
      _visit(<double>[effect.stillFrom], cycle, () => _wait(effect, cycle));
    }
  }

  /// Sits out the part of a cycle that is a still picture. The clock is stopped
  /// for it, so no frames are asked for at all until the next beat.
  void _wait(IconEffect effect, Duration cycle) {
    _pause?.cancel();
    _pause = Timer(cycle * (1 - effect.stillFrom), () {
      _pause = null;
      _clock.value = 0;
      _goRound(effect, cycle);
    });
  }

  /// Runs the clock through [stops] at an even pace, a whole [cycle] being the
  /// way from 0 to 1, and [then] goes on.
  void _visit(List<double> stops, Duration cycle, VoidCallback? then) {
    if (stops.isEmpty) return then?.call();
    final next = stops.first;
    unawaited(
      _clock
          .animateTo(next, duration: cycle * (next - _clock.value).abs())
          .then<void>((_) => _visit(stops.sublist(1), cycle, then)),
    );
  }

  /// Holds [effect] at its settled frame.
  void rest(IconEffect effect) {
    cancel();
    _clock.value = effect.restValue;
  }

  /// Holds [effect] at the frame a play of it ends on. A loop has none, and
  /// rests.
  void finish(IconEffect effect) {
    cancel();
    _clock.value = effect.loops ? effect.restValue : 1;
  }

  /// Brings [effect] from wherever it is to its settled frame in a hurry, and
  /// [then] goes on: at once, if it is there already.
  void windDown(IconEffect effect, VoidCallback then) {
    cancel();
    final at = _clock.value;
    // A loop that starts over is as much at rest where it ends as where it
    // begins, and between beats it is not moving at all.
    final seamless = effect.loops && !effect.autoReverse;
    final target =
        seamless && effect.restValue == 0 && at > 0.5 ? 1.0 : effect.restValue;
    if (at == target || (seamless && at >= effect.stillFrom)) return then();
    final due = effect.duration * (target - at).abs();
    unawaited(
      _clock
          .animateTo(
            target,
            duration: due < _hurry ? due : _hurry,
            curve: Curves.easeOut,
          )
          .then<void>((_) => then()),
    );
  }

  /// Whether [play] is under way, including the pause between two beats.
  bool get isPlaying => _clock.isAnimating || _pause != null;

  /// Stops whatever is playing where it is.
  void cancel() {
    _pause?.cancel();
    _pause = null;
    _clock.stop();
  }
}
