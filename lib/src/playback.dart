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
  /// is, and simply does not show.
  List<IconGeometry>? requestIcons(
    List<String> icons,
    ValueChanged<List<IconGeometry>> whenReady,
  ) {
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
      _report(icons, error, stack);
      return null;
    }
    Future.wait(<Future<IconGeometry>>[
      for (final icon in icons) IconGeometry.load(icon),
    ]).then(
      (loaded) {
        if (mounted && ticket == _ticket) whenReady(loaded);
      },
      onError: (Object error, StackTrace stack) {
        if (mounted && ticket == _ticket) _report(icons, error, stack);
      },
    );
    return null;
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

  static void _report(List<String> icons, Object error, StackTrace stack) {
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
          'while loading ${icons.map((i) => '"${name(i)}"').join(' and ')}',
        ),
      ),
    );
  }
}

/// Runs a widget's clock on behalf of everything an animated icon answers to:
/// autoplay, a remote control, the reduced-motion setting, and geometry that
/// may still be on its way.
///
/// The widget says what starting, resting and finishing look like; this decides
/// when each of them happens, once, for all of them.
mixin IconPlayback<W extends StatefulWidget>
    on SingleTickerProviderStateMixin<W> {
  /// The clock. Made with the state rather than on first use: a ticker created
  /// for the first time while a widget is being disposed throws.
  late final AnimationController clock;

  bool _reduced = false;
  bool _settled = false;
  bool _started = false;

  /// A command that came in before there was anything to play it on.
  bool? _pending;

  /// Whether the system asks for reduced motion.
  bool get reducedMotion => _reduced;

  /// The duration of one play.
  Duration get clockDuration;

  /// Whether to play as soon as there is something to play.
  bool get playsAtOnce;

  /// The remote control, if the widget was given one.
  IconicAnimatedIconController? remoteOf(W widget);

  /// Whether the geometry has arrived.
  bool get isReady;

  /// Plays from the beginning.
  void start();

  /// Shows the frame the icon waits on before it plays.
  void rest();

  /// Shows the frame it ends on, without playing.
  void finish();

  /// Answers a stop. Resting is what most icons do.
  void halt() => rest();

  /// Runs [action] once the current frame is done, if the widget is still
  /// there: the moment to tell a parent something it may rebuild over.
  void afterFrame(VoidCallback action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) action();
    });
  }

  @override
  void initState() {
    super.initState();
    clock = AnimationController(vsync: this, duration: clockDuration);
    remoteOf(widget)?.addListener(_onRemote);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read here and kept: a listener may run on an element that has been
    // deactivated, where looking up an ancestor throws.
    final was = _reduced;
    _reduced = IconMotion.reduced(context);
    if (_settled && _started && was != _reduced) {
      _reduced
          ? finish()
          : playsAtOnce
          ? start()
          : rest();
    }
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
    clock.dispose();
    super.dispose();
  }

  /// Settles a newly shown icon: plays it, or holds it at rest. Does nothing
  /// until the geometry is there, and nothing the second time round.
  void settle() {
    if (_settled || !_started || !isReady) return;
    _settled = true;
    final play = _pending ?? playsAtOnce;
    _pending = null;
    play ? _play() : rest();
  }

  /// Forgets that the icon has settled, because it is about to show another.
  void unsettle() => _settled = false;

  void _play() => _reduced ? finish() : start();

  void _onRemote() {
    if (!mounted) return;
    final play = !remoteOf(widget)!.stopRequested;
    if (!_settled) {
      _pending = play;
    } else {
      play ? _play() : halt();
    }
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

  /// Whether something outside is holding the clock.
  bool get isScrubbed;

  /// Called when a play reaches its end undisturbed.
  void ended();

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
    if (isScrubbed) return;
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
    afterFrame(ended);
  }

  /// Follows a change of [runsBackwards]: a fresh play from an end, and from
  /// anywhere else the play on screen run back the way it came.
  void turnRound() {
    if (!isReady || isScrubbed) return;
    if (reducedMotion) return finish();
    if (!isToggle && !playsAtOnce && !clock.isAnimating) return rest();
    clock.value == (runsBackwards ? 1 : 0)
        ? start()
        : _whenDone(turnTo(!runsBackwards));
  }

  /// Runs the clock from wherever it is to its far end, or back to its near
  /// one, in proportion to how far that is and easing to a stop.
  TickerFuture turnTo(bool farEnd) {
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

/// Plays an [IconEffect] on an animation controller.
final class EffectPlayer {
  /// Plays on [_clock].
  EffectPlayer(this._clock);

  final AnimationController _clock;
  Timer? _pause;

  /// Plays [effect] from the start, [timeScale] times slower than it asks.
  /// [onEnd] runs when a play that does not loop reaches its end undisturbed.
  void play(IconEffect effect, {double timeScale = 1, VoidCallback? onEnd}) {
    cancel();
    final cycle = effect.duration * timeScale;
    if (!effect.loops) {
      _clock.duration = cycle;
      unawaited(_clock.forward(from: 0).then<void>((_) => onEnd?.call()));
      return;
    }
    if (effect.autoReverse || effect.stillFrom >= 1) {
      _clock.value = 0;
      unawaited(_clock.repeat(reverse: effect.autoReverse, period: cycle));
      return;
    }
    // The rest of each cycle is a still picture. Stopping the clock for it
    // means no frames are asked for at all until the next beat.
    final beat = cycle * effect.stillFrom;
    void next() {
      _clock.duration = beat;
      _clock.value = 0;
      unawaited(
        _clock
            .animateTo(effect.stillFrom, duration: beat)
            .then<void>((_) => _pause = Timer(cycle - beat, next)),
      );
    }

    next();
  }

  /// Holds [effect] at its settled frame.
  void rest(IconEffect effect) {
    cancel();
    _clock.value = effect.restValue;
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
