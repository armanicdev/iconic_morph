// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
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
  /// is, unless it is to be taken [quietly], and simply does not show.
  /// [whenBroken] is told.
  List<IconGeometry>? requestIcons(
    List<String> icons,
    ValueChanged<List<IconGeometry>> whenReady, {
    VoidCallback? whenBroken,
    bool quietly = false,
  }) {
    final ticket = ++_ticket;
    final ready = icons.map(_peek).nonNulls.toList();
    if (ready.length == icons.length) return ready;

    final broken = <String, (Object, StackTrace)>{};
    Future.wait(<Future<IconGeometry?>>[
      for (final icon in icons)
        IconGeometry.load(icon).then<IconGeometry?>(
          (geometry) => geometry,
          onError: (Object error, StackTrace stack) {
            broken[icon] = (error, stack);
            return null;
          },
        ),
    ]).then((loaded) {
      if (!mounted || ticket != _ticket) return;
      if (broken.isEmpty) return whenReady(loaded.nonNulls.toList());
      if (!quietly) {
        broken.forEach(
          (icon, fault) =>
              reportBrokenIcons(<String>[icon], fault.$1, fault.$2),
        );
      }
      whenBroken?.call();
    });
    return null;
  }

  /// [icon] if it is ready now. What is wrong with one that cannot be read,
  /// loading it will tell.
  static IconGeometry? _peek(String icon) {
    try {
      return IconGeometry.peek(icon);
    } on FormatException {
      return null;
    }
  }

  /// Forgets what was asked for, if it is still on its way.
  void dropRequest() => _ticket++;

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
/// autoplay, a remote control, the reduced-motion setting, and icons that may
/// still be on their way, or never come.
///
/// The widget says what starting, resting and finishing look like; this decides
/// when each of them happens, once, for all of them.
mixin IconPlayback<W extends StatefulWidget>
    on SingleTickerProviderStateMixin<W>, IconRequests<W>, MotionPreference<W> {
  /// The clock. Made with the state rather than on first use: a ticker created
  /// for the first time while a widget is being disposed throws.
  late final AnimationController clock;

  /// Whether the widget is in the tree, and whether what it asked for is there.
  bool _started = false, _arrived = false;

  /// Whether the icon asked for is the one that shows, playing or at rest. Until
  /// it has come, the one before it goes on with what it was doing.
  bool get isSettled => _settled;
  bool _settled = false;

  /// Whether the icon asked for cannot be had. It still plays, unseen, so that
  /// nobody waits in vain for it to end.
  bool _blank = false;

  /// The geometry last taken.
  List<IconGeometry>? _icons;

  /// What the icon that is on its way has been told to do.
  bool? _pending;

  /// Whether the icon on screen was last told to play.
  bool _wanted = false;

  /// What it has been told since the last frame, and so in one breath with
  /// whatever is new about the widget by the next. Of `setState` and `play()` in
  /// one handler, it hears of the second first.
  bool? _told;

  /// Whether it was told to play since the last frame, and so has not been seen to
  /// set off yet.
  bool get isFresh => _told ?? false;

  /// Whether it plays what is new without being told to: not where it was told to
  /// stop in one breath with that.
  bool get _playsByItself => autoplayOf(widget) && _told != false;

  /// Whether something about how the icons are played has changed that waits for
  /// the next play.
  bool _behind = false;

  /// Runs out when a play that nobody saw would have.
  Timer? _skipped;

  /// The icons [widget] shows.
  List<String> iconsOf(W widget);

  /// The remote control, if [widget] was given one.
  IconicAnimatedIconController? remoteOf(W widget);

  /// Whether [widget] plays as soon as there is something to play.
  bool autoplayOf(W widget);

  /// Who is told that a play has reached its end undisturbed.
  VoidCallback? get onEnd;

  /// Takes the geometry of the icons, which is null if one of them cannot be
  /// had, along with everything else the widget says of how to play them. Answers
  /// whether there is anything to see.
  bool take(List<IconGeometry>? icons);

  /// The duration of one play.
  Duration get clockDuration;

  /// Whether a play goes on until it is stopped.
  bool get playsOn => false;

  /// Whether anything is moving, or only pausing between two beats.
  bool get isMoving => clock.isAnimating;

  /// Whether a play is under way, rather than over or being wound down. A loop
  /// is, once it has been told to play, even where reduced motion holds it still.
  bool get isPlaying => _wanted && (isMoving || _skipped != null || playsOn);

  /// How much of the play on screen is still to come, 0..1.
  double get toGo => 1 - clock.value;

  /// Whether something outside holds the clock, so that there is no playing it.
  bool get isHeld => false;

  /// Whether to go straight to where a motion ends.
  bool get jumps => reducedMotion || _blank;

  /// Plays from the beginning.
  void start();

  /// Shows the frame the icon waits on before it plays.
  void rest();

  /// Shows the frame a play ends on.
  void finish();

  /// Brings the icon back from wherever it is to the frame it waits on.
  void windDown();

  @override
  void initState() {
    super.initState();
    clock = iconClock(this, duration: clockDuration);
    remoteOf(widget)?.addListener(_onRemote);
    reloadIcons();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _settle();
  }

  @override
  void didUpdateWidget(W oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pace = clock.duration;
    clock.duration = clockDuration;
    final before = remoteOf(oldWidget), now = remoteOf(widget);
    if (!identical(before, now)) {
      before?.removeListener(_onRemote);
      now?.addListener(_onRemote);
    }
    if (listEquals(iconsOf(oldWidget), iconsOf(widget))) {
      // Anything else that has changed comes with the icons that are on their
      // way, if there are any.
      if (!_settled) return;
      changed(oldWidget);
      if (isFresh && _wanted && clockDuration != pace) play();
    } else {
      if (_settled) _pending = _told; // for that was meant for these
      _settled = _arrived = false;
      _unskip();
      reloadIcons();
    }
  }

  /// Follows whatever else has changed since [old], the icons being the same.
  void changed(W old) {
    if (!autoplayOf(old) && _playsByItself && !isPlaying) play();
  }

  @override
  void dispose() {
    remoteOf(widget)?.removeListener(_onRemote);
    _skipped?.cancel();
    clock.dispose();
    super.dispose();
  }

  @override
  void reloadIcons() {
    void show(List<IconGeometry>? icons) {
      _icons = icons;
      _arrived = true;
      _behind = false;
      _blank = !take(icons);
      _settle();
    }

    final ready = requestIcons(
      iconsOf(widget),
      (loaded) => setState(() => show(loaded)),
      whenBroken: () => setState(() => show(null)),
    );
    if (ready != null) show(ready);
  }

  /// Takes the same icons again, for something about how they are played has
  /// changed. What is in mid-air goes on as it was, for it would jump.
  void retake() {
    _behind = isMoving && !isFresh && !isHeld;
    if (!_behind && _icons != null) _blank = !take(_icons);
  }

  /// Does so now if there was no doing it then. The clock has to be standing.
  void catchUp() {
    if (_behind) setState(retake);
  }

  /// Settles a newly shown icon: plays it, or holds it at rest. A newer version
  /// of the one that shows goes on with what that was doing.
  void _settle() {
    if (_settled || !_started || !_arrived) return;
    _settled = true;
    final plays = _pending ?? autoplayOf(widget);
    _pending = null;
    _wanted = false;
    plays && !isHeld ? play() : rest();
  }

  /// Follows a change of what there is to play: plays it where something was
  /// playing or it plays by itself, and otherwise waits with it to be told.
  void playInstead() {
    if (isPlaying || _playsByItself) return play();
    isMoving ? windDown() : rest();
  }

  /// Plays from the beginning, or where there is nothing to see of that, shows
  /// where it ends.
  void play() {
    if (isHeld) return;
    _wanted = true;
    _unskip();
    jumps ? skip() : start();
  }

  /// Shows where a play ends, and says that it has ended when it would have.
  ///
  /// Not at once: an icon told to go the other way each time it arrives would
  /// change with every frame, and flash at the very people who asked for calm.
  /// [left] is how much of the play was still to come.
  void skip({double left = 1}) {
    _unskip();
    finish();
    if (playsOn) return;
    _skipped = Timer(clockDuration * left, () {
      _skipped = null;
      ended();
    });
  }

  void _unskip() {
    _skipped?.cancel();
    _skipped = null;
  }

  /// Says that a play has reached its end. That of an icon which is about to go
  /// is of no interest any more.
  void ended() {
    if (_settled) onEnd?.call();
  }

  @override
  void motionPreferenceChanged() {
    if (isHeld || _blank) return;
    if (!reducedMotion) {
      // Only a loop has anything left to show.
      if (playsOn && _wanted) start();
    } else if (isMoving || playsOn) {
      if (!_wanted) return rest();
      _settled ? skip(left: toGo) : finish();
    }
  }

  void _onRemote() {
    if (!mounted) return;
    final wanted = !remoteOf(widget)!.stopRequested;
    if (!_settled) _pending = wanted;
    if (wanted && !_settled) return; // it is meant for the icon on its way
    _told = wanted;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _told = null)
      ..ensureVisualUpdate(); // or it would be remembered until there is one
    if (wanted) return play();
    _wanted = false;
    _unskip();
    if (isHeld) return;
    jumps ? rest() : windDown();
  }
}

/// The part of [IconPlayback] a morph adds: a clock that runs from one icon to
/// the other and back, and can be turned round on the way.
mixin TwoWayPlayback<W extends StatefulWidget> on IconPlayback<W> {
  /// Whether [widget] wants the morph played from its far end.
  bool isBackwards(W widget);

  /// Whether the widget stands for a state, and so shows the icon that state
  /// ends on to begin with, and only moves when the state changes.
  bool get isToggle;

  /// Where something outside is holding the clock of [widget], if it is.
  double? scrubOf(W widget);

  @override
  bool get isHeld => scrubOf(widget) != null;

  bool get _backwards => isBackwards(widget);

  @override
  double get toGo => _backwards ? clock.value : 1 - clock.value;

  /// The end of the clock the morph waits at.
  bool get _waitsFar => _backwards != isToggle;

  /// Whether it is the second icon, rather than the first, that stands for the
  /// morph where there is none to see: the one it is about to show, or the one it
  /// has come to.
  bool get isFar => switch (scrubOf(widget)) {
    final held? => held > 0.5,
    _ => isSettled ? clock.value > 0.5 : _waitsFar,
  };

  /// Whether the play on screen set off from the far end. Its easing is
  /// mirrored to suit, so it launches and settles the right way round.
  ///
  /// Kept apart from [isBackwards] because a play turned round in mid-air must go
  /// on being drawn as it was: to mirror it there would jump.
  bool get mirrored => _mirrored;
  bool _mirrored = false;

  void _setOff() {
    if (_mirrored != _backwards) setState(() => _mirrored = _backwards);
  }

  @override
  void didUpdateWidget(W oldWidget) {
    // Let go of, it stays where it was put, whatever else is new.
    final held = scrubOf(oldWidget);
    if (held != null && !isHeld) clock.value = held;
    super.didUpdateWidget(oldWidget);
  }

  @override
  void changed(W old) {
    final turned = _backwards != isBackwards(old);
    if (isHeld) {
      _unskip();
      clock.stop();
      catchUp();
      if (turned) _setOff();
    } else if (scrubOf(old) != null) {
      isFresh ? play() : _letGo(); // which see to a new direction as well
    } else if (turned) {
      _turnRound();
    } else {
      super.changed(old);
    }
  }

  @override
  void start() {
    clock.stop();
    catchUp();
    _setOff();
    _whenDone(_backwards ? clock.reverse(from: 1) : clock.forward(from: 0));
  }

  @override
  void rest() {
    _setOff();
    clock.value = _waitsFar ? 1 : 0;
  }

  @override
  void finish() {
    _setOff();
    clock.value = _backwards ? 0 : 1;
  }

  @override
  void windDown() => unawaited(_turnTo(_waitsFar));

  /// Carries on from where it was held: to its end if it plays by itself, and
  /// otherwise back to where it waits.
  void _letGo() {
    _wanted = _playsByItself;
    if (jumps) {
      _wanted ? skip() : rest();
    } else {
      _wanted ? _whenDone(_turnTo(!_backwards)) : windDown();
    }
  }

  /// Plays afresh from an end, and from anywhere else runs the play on screen
  /// back the way it came.
  void _turnRound() {
    if (!isToggle && !isPlaying && !_playsByItself) {
      return isMoving ? windDown() : rest();
    }
    // Told to play and to turn round in one breath, it has not set off yet.
    final waits = isFresh && clock.value == (_mirrored ? 1 : 0);
    _wanted = true;
    _unskip();
    if (jumps) return skip();
    waits || clock.value == (_backwards ? 1 : 0)
        ? start()
        : _whenDone(_turnTo(!_backwards));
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

  /// Counts what has been called off. A clock says that it has got somewhere a
  /// moment after it has, and by then it may have been told otherwise.
  int _calledOff = 0;

  void _after(TickerFuture way, VoidCallback then) {
    final before = _calledOff;
    unawaited(way.then<void>((_) => _calledOff == before ? then() : null));
  }

  /// Whether a loop that goes forward and back is on its way back to where it
  /// comes round.
  bool _homeward = false;

  /// Whether what is on screen is only being brought to a close.
  bool get isWindingDown => _windsDown;
  bool _windsDown = false;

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
    final swings = _swings(effect);
    _clock.value = swings ? effect.restValue : 0;
    if (!effect.loops || once) {
      _visit(
        swings ? <double>[1, 0, effect.restValue] : const <double>[1],
        cycle,
        onEnd,
      );
    } else {
      _goRound(effect, cycle);
    }
  }

  /// Whether [effect] goes forward and back, and so is only half way at 1.
  static bool _swings(IconEffect effect) => effect.loops && effect.autoReverse;

  /// Changes the speed of [effect], which is looping, without missing a beat.
  void retime(IconEffect effect, double timeScale) {
    final cycle = effect.duration * timeScale;
    if (_pause != null) return _wait(effect, cycle);
    // On its way back, it goes on back before it comes round again.
    final isBack = _homeward || _clock.status == AnimationStatus.reverse;
    cancel();
    if (!isBack) return _goRound(effect, cycle);
    _homeward = true;
    _visit(const <double>[0], cycle, () {
      _homeward = false;
      _goRound(effect, cycle);
    });
  }

  /// Takes [effect] up again from where it is, after all, in the middle of being
  /// brought to a close.
  void resume(IconEffect effect, {double timeScale = 1, VoidCallback? onEnd}) {
    cancel();
    final cycle = effect.duration * timeScale;
    effect.loops
        ? _goRound(effect, cycle)
        : _visit(const <double>[1], cycle, onEnd);
  }

  void _goRound(IconEffect effect, Duration cycle) {
    if (cycle <= Duration.zero) return rest(effect); // round and round at once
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
    _after(
      _clock.animateTo(next, duration: cycle * (next - _clock.value).abs()),
      () => _visit(stops.sublist(1), cycle, then),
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
  /// [then] goes on: at once, if it is there.
  void windDown(IconEffect effect, VoidCallback then) {
    cancel();
    void settle() {
      _windsDown = false;
      _clock.value = effect.restValue;
      then();
    }

    // Most effects leave the icon as they found it. Then it is at rest once a
    // play has run its course, or between two beats, and going on to there may be
    // the shorter way.
    final canEnd = effect.endsAtRest && !_swings(effect);
    final at = _clock.value, end = math.min(1.0, effect.stillFrom);
    if (at == effect.restValue || (canEnd && at >= end)) return settle();
    final target =
        canEnd && end - at < (at - effect.restValue).abs()
            ? end
            : effect.restValue;
    final due = effect.duration * (target - at).abs();
    _windsDown = true;
    _after(
      _clock.animateTo(
        target,
        duration: due < _hurry ? due : _hurry,
        curve: Curves.easeOut,
      ),
      settle,
    );
  }

  /// Whether [play] is under way, including the pause between two beats.
  bool get isPlaying => _clock.isAnimating || _pause != null;

  /// Stops whatever is playing where it is.
  void cancel() {
    _calledOff++;
    _homeward = _windsDown = false;
    _pause?.cancel();
    _pause = null;
    _clock.stop();
  }
}
