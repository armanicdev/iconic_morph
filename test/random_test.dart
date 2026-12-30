import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';
import 'support/stage.dart';

/// Puts each widget through whatever comes to a die, lets it come to rest, and
/// holds what it shows, what it said and what it is still doing against what its
/// documentation promises.
///
/// For more than a quick look:
/// `flutter test test/random_test.dart --dart-define=RUNS=2000`. A run that
/// fails prints what happened in it, and can be had again by its number, with
/// `FIRST`.
const int runs = int.fromEnvironment('RUNS', defaultValue: 40);
const int first = int.fromEnvironment('FIRST');

/// Icons there from the start, and icons that may be a while. One of those will
/// never come.
const Map<String, String> atOnce = {
  'menu': Icons.menu,
  'close': Icons.close,
  'heart': Icons.heart,
  'ring': Icons.ring,
};
const Map<String, String> inTime = {
  'slow 1': 'M4 12h16',
  'slow 2': 'M12 4v16',
  'slow 3': 'M4 4L20 20M4 8L16 20',
  'slow broken': '',
};

const IconMorphPlan plan = IconMorphPlan(duration: ms200);

/// One run: a widget, everything it can be given, and what has happened to it.
class Run {
  Run(this.tester, int number, this.subject) : random = math.Random(number);

  final WidgetTester tester;
  final Subject subject;
  final math.Random random;
  final Gate gate = Gate(inTime);
  final IconicAnimatedIconController remote = IconicAnimatedIconController();
  final GlobalKey key = GlobalKey();

  final List<String> log = [];
  final List<String> wrong = [];

  late String icon = anIcon(broken: false), other = anIcon(broken: false);
  bool reverse = false, autoplay = true;
  double? scrub;
  IconEffect? intro, idle;
  IconEffect effect = const IconTrimDraw(duration: ms200);

  Color _color = black;
  bool reduced = false, _ticking = true, _onTheLeft = true;
  int _now = 0;

  bool chance(double p) => random.nextDouble() < p;
  T pick<T>(Iterable<T> from) => from.elementAt(random.nextInt(from.length));

  /// The name of some icon.
  String anIcon({bool broken = true}) => pick([
    ...atOnce.keys,
    ...atOnce.keys,
    ...inTime.keys.where((icon) => broken || !icon.endsWith('broken')),
  ]);

  static String source(String icon) => atOnce[icon] ?? icon;

  bool isThere(String icon) => atOnce.containsKey(icon) || gate.isOpen(icon);

  void note(String what) => log.add('$_now ms: $what');

  Future<void> _rebuild() async {
    final child = KeyedSubtree(key: key, child: subject.build(this));
    await tester.pumpWidget(
      host(
        reduced: reduced,
        color: _color,
        TickerMode(
          enabled: _ticking,
          child: Row(
            children: [
              SizedBox(child: _onTheLeft ? child : null),
              Center(child: _onTheLeft ? null : child),
            ],
          ),
        ),
      ),
    );
    subject
      ..justTold = null
      ..look(this);
  }

  Future<void> _wait(int ms) async {
    _now += ms;
    await tester.pump(Duration(milliseconds: ms));
    subject
      ..justTold = null
      ..look(this);
  }

  /// Lets whatever has just been loaded arrive.
  Future<void> _arrive() async {
    await _wait(0);
    await _wait(0);
  }

  Future<void> _anything() async {
    switch (random.nextInt(100)) {
      case < 35:
        await _wait(pick(const [1, 8, 16, 40, 90, 200, 201, 450]));
      case < 60:
        subject.change(this);
        await _rebuild();
      case < 68:
        _color = pick(const [black, Color(0xFF000001), Color(0xFF000002)]);
        note('another colour');
        await _rebuild();
      case < 73:
        reduced = !reduced;
        note('reduced motion: $reduced');
        await _rebuild();
      case < 77:
        _ticking = !_ticking;
        note('ticking: $_ticking');
        await _rebuild();
        await _arrive(); // what is over by now says so first
      case < 80:
        _onTheLeft = !_onTheLeft;
        note('moved');
        await _rebuild();
      case < 88 when subject.isRemote:
        final play = chance(0.6);
        note(play ? 'play()' : 'stop()');
        subject
          ..justTold = play
          ..told(this, play: play);
        play ? remote.play() : remote.stop();
        if (chance(0.5)) await _wait(0);
      case < 94:
        final icon = pick(inTime.keys);
        note('$icon arrives');
        gate.open(icon);
        await _arrive();
      case < 96:
        note('hot reload');
        tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
        await _arrive();
      case _:
        subject.change(this);
        _color = pick(const [black, Color(0xFF000001)]);
        if (chance(0.3)) reduced = !reduced;
        note('… all in one frame, reduced motion: $reduced');
        await _rebuild();
    }
  }

  Future<void> play() async {
    subject.begin(this);
    await _rebuild();
    for (var i = 0; i < 25; i++) {
      await _anything();
    }
    // Everything comes, and comes to rest.
    note('that was all');
    _ticking = true;
    inTime.keys.forEach(gate.open);
    await _arrive();
    subject.end(this);
    await _rebuild();
    for (var i = 0; i < 300; i++) {
      await _wait(16);
    }
    subject.check(this);
    if (subject.owed) wrong.add('it never said that it had ended');
    final goesOn = subject.goesOn(this);
    if (goesOn != null && tester.binding.hasScheduledFrame != goesOn) {
      wrong.add(goesOn ? 'it has stopped' : 'it still asks for frames');
    }
    final shown = subject.shown(this);
    if (shown == null) return;
    if (isBlank(tester)) return wrong.add('there is nothing to see');
    final markup =
        atOnce[shown] ??
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" '
            'stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
            '<path d="${inTime[shown]}"/></svg>';
    if (await offFrom(tester, markup) > 0.02) {
      wrong.add('it does not show $shown');
    }
  }
}

/// A widget, and what is to be expected of it.
abstract class Subject {
  /// Whether it has yet to say that a play has ended.
  bool owed = false;

  /// What it has been told since the last frame. That goes for whatever it is
  /// given by the next.
  bool? justTold;

  bool get isRemote => false;

  void begin(Run run) {}
  Widget build(Run run);
  void change(Run run);

  /// Called when the widget is told to play or to stop, just before.
  void told(Run run, {required bool play}) {}

  /// Called after every frame.
  void look(Run run) {}

  /// Leaves everything as it is to come to rest.
  void end(Run run) {}
  void check(Run run) {}

  /// Whether it goes on for ever, or null if either will do.
  bool? goesOn(Run run) => false;

  /// The icon that is there in the end, or null if there is no telling.
  String? shown(Run run);

  void ended(Run run) {
    run.note('it has ended');
    if (!owed) run.wrong.add('it said that something ended which had not');
    owed = false;
  }
}

class HeroSubject extends Subject {
  /// The icon it last said it had settled on.
  String? _settled;

  @override
  bool get isRemote => true;

  @override
  void begin(Run run) {
    if (run.chance(0.5)) run.intro = const IconTrimDraw(duration: ms200);
    if (run.chance(0.5)) run.idle = const IconBreathe();
    run.note('${run.icon}, intro ${run.intro}, idle ${run.idle}');
  }

  @override
  Widget build(Run run) {
    final icon = run.icon;
    return IconicMorphHero(
      Run.source(icon),
      plan: plan,
      reverse: run.reverse,
      intro: run.intro,
      idle: run.idle,
      actionEffect: const IconTrace(duration: ms200),
      actionController: run.remote,
      onSettled: () {
        run.note('settled');
        _settled = icon;
        final paint = find.byType(CustomPaint).evaluate().single.widget;
        if ((paint as CustomPaint).painter is IconicMorphPainter) {
          run.wrong.add('it said that it had settled in mid-air');
        }
      },
    );
  }

  @override
  void change(Run run) {
    if (run.chance(0.2)) {
      run.idle = run.pick(const [null, IconBreathe(), IconBlink()]);
    }
    run
      ..icon = run.anIcon()
      ..reverse = run.chance(0.5)
      ..note('${run.icon}, reverse ${run.reverse}, idle ${run.idle}');
  }

  @override
  void end(Run run) {
    run
      ..idle = null
      ..icon = run.anIcon(broken: false)
      ..note(run.icon);
  }

  @override
  void check(Run run) {
    if (_settled != run.icon) run.wrong.add('it last settled on $_settled');
  }

  @override
  String shown(Run run) => run.icon;
}

class ToggleSubject extends Subject {
  ToggleSubject({required this.shape});

  final bool shape;

  @override
  void begin(Run run) =>
      run
        ..reverse = run.chance(0.5)
        ..note('${run.icon} / ${run.other}, off: ${run.reverse}');

  @override
  Widget build(Run run) {
    final off = Run.source(run.icon), on = Run.source(run.other);
    return shape
        ? IconicShapeMorph.toggle(
          off: off,
          on: on,
          isOn: !run.reverse,
          duration: ms200,
        )
        : IconicMorph.toggle(off: off, on: on, isOn: !run.reverse, plan: plan);
  }

  void _anotherPair(Run run, {bool broken = true}) =>
      run
        ..icon = run.anIcon(broken: broken)
        ..other = run.anIcon(broken: broken);

  @override
  void change(Run run) {
    if (run.chance(0.15)) _anotherPair(run);
    if (run.chance(0.8)) run.reverse = !run.reverse;
    run.note('${run.icon} / ${run.other}, off: ${run.reverse}');
  }

  @override
  void end(Run run) {
    if (run.chance(0.3)) _anotherPair(run);
    while ('${run.icon}${run.other}'.contains('broken')) {
      _anotherPair(run, broken: false);
    }
    run.note('${run.icon} / ${run.other}, off: ${run.reverse}');
  }

  @override
  String shown(Run run) => run.reverse ? run.icon : run.other;
}

/// What plays when its icons are there, or when it is told to.
abstract class PlayingSubject extends Subject {
  /// Whether the icons asked for are on screen.
  bool here = false;

  /// What it has been told before they were.
  bool? _pending;

  /// Whether it plays, or has.
  bool plays = false;

  @override
  bool get isRemote => true;

  bool areThere(Run run);
  bool isHeld(Run run) => false;

  /// Whether a play comes to an end by itself.
  bool ends(Run run) => true;

  void set(Run run, {required bool to}) {
    plays = to;
    owed = to && ends(run) && !isHeld(run);
  }

  @override
  void look(Run run) {
    if (here || !areThere(run)) return;
    here = true;
    set(run, to: _pending ?? run.autoplay);
    _pending = null;
  }

  @override
  void told(Run run, {required bool play}) {
    if (!here) {
      _pending = play;
    } else if (!isHeld(run)) {
      set(run, to: play);
    }
  }

  /// Goes over to other icons, at once if they are there.
  void leave(Run run) {
    if (here) _pending = justTold;
    owed = here = false;
    look(run);
  }

  void changeIcons(Run run, {bool broken = true}) {
    final before = (run.icon, run.other);
    run
      ..icon = run.anIcon(broken: broken)
      ..other = run.anIcon(broken: broken);
    if (before == (run.icon, run.other)) return;
    leave(run);
  }
}

class MorphSubject extends PlayingSubject {
  MorphSubject({required this.shape});

  final bool shape;

  @override
  bool areThere(Run run) => run.isThere(run.icon) && run.isThere(run.other);

  @override
  bool isHeld(Run run) => run.scrub != null;

  void _describe(Run run) => run.note(
    '${run.icon} → ${run.other}, reverse ${run.reverse}, '
    'scrub ${run.scrub}',
  );

  @override
  void begin(Run run) {
    run
      ..autoplay = run.chance(0.7)
      ..reverse = run.chance(0.5)
      ..note('autoplay ${run.autoplay}');
    _describe(run);
  }

  @override
  Widget build(Run run) {
    final from = Run.source(run.icon), to = Run.source(run.other);
    return shape
        ? IconicShapeMorph(
          from,
          to,
          duration: ms200,
          reverse: run.reverse,
          autoplay: run.autoplay,
          controller: run.remote,
          scrub: run.scrub,
          onEnd: () => ended(run),
        )
        : IconicMorph(
          from,
          to,
          plan: plan,
          reverse: run.reverse,
          autoplay: run.autoplay,
          controller: run.remote,
          scrub: run.scrub,
          onEnd: () => ended(run),
        );
  }

  @override
  void change(Run run) {
    switch (run.random.nextInt(10)) {
      case < 2:
        changeIcons(run);
      case < 6:
        run.reverse = !run.reverse;
        if (run.autoplay && here) set(run, to: justTold ?? true);
      case < 8:
        run.scrub = run.random.nextInt(11) / 10;
        owed = false;
        if (run.chance(0.3)) run.reverse = !run.reverse;
      case _:
        final held = isHeld(run);
        run.scrub = null;
        if (held && run.chance(0.5)) run.reverse = !run.reverse;
        if (held && here) set(run, to: justTold ?? run.autoplay);
    }
    _describe(run);
  }

  @override
  void end(Run run) {
    final held = isHeld(run);
    run.scrub = null;
    if (held && here) set(run, to: run.autoplay);
    while ('${run.icon}${run.other}'.contains('broken')) {
      changeIcons(run, broken: false);
    }
    _describe(run);
  }

  /// Without autoplay, a turn in mid-air is one thing and a turn at rest
  /// another, and which it was is for the clock to know.
  @override
  String? shown(Run run) =>
      !run.autoplay
          ? null
          : plays != run.reverse
          ? run.other
          : run.icon;
}

class IconSubject extends PlayingSubject {
  static const List<IconEffect> _effects = [
    IconTrimDraw(duration: ms200),
    IconSpin3D(duration: ms200),
    IconConverge(duration: ms200),
    IconBreathe(),
    IconSpin3D(loops: true),
    IconBlink(),
  ];

  @override
  bool areThere(Run run) => run.isThere(run.icon);

  @override
  bool ends(Run run) => !run.effect.loops;

  void _describe(Run run) => run.note('${run.icon}, ${run.effect}');

  @override
  void begin(Run run) {
    run
      ..autoplay = run.chance(0.7)
      ..effect = run.pick(_effects)
      ..note('autoplay ${run.autoplay}');
    _describe(run);
  }

  @override
  Widget build(Run run) => IconicAnimatedIcon(
    Run.source(run.icon),
    effect: run.effect,
    autoplay: run.autoplay,
    controller: run.remote,
    onEnd: () => ended(run),
  );

  @override
  void changeIcons(Run run, {bool broken = true}) {
    final before = run.icon;
    run.icon = run.anIcon(broken: broken);
    if (before == run.icon) return;
    leave(run);
  }

  @override
  void change(Run run) {
    // Without autoplay a new effect is only played where one was playing, and
    // that is for the clock to know.
    if (!run.autoplay || run.chance(0.5)) {
      changeIcons(run);
    } else {
      final before = run.effect;
      run.effect = run.pick(_effects);
      if (here && before != run.effect) set(run, to: justTold ?? true);
    }
    _describe(run);
  }

  @override
  void end(Run run) {
    while (run.icon.endsWith('broken')) {
      changeIcons(run, broken: false);
    }
    _describe(run);
  }

  bool _isLooping(Run run) => run.effect.loops && plays && !run.reduced;

  /// A blink asks for frames only now and then.
  @override
  bool? goesOn(Run run) =>
      !run.autoplay || run.effect is IconBlink ? null : _isLooping(run);

  @override
  String? shown(Run run) => _isLooping(run) ? null : run.icon;
}

class SwapSubject extends Subject {
  String? _shown;

  @override
  void look(Run run) {
    if (_shown == run.icon || !run.isThere(run.icon)) return;
    owed = _shown != null;
    _shown = run.icon;
  }

  @override
  void begin(Run run) => run.note(run.icon);

  @override
  Widget build(Run run) => IconicBlurSwap(
    Run.source(run.icon),
    duration: ms200,
    onEnd: () => ended(run),
  );

  @override
  void change(Run run) {
    run
      ..icon = run.anIcon()
      ..note(run.icon);
    look(run);
  }

  @override
  void end(Run run) {
    while (run.icon.endsWith('broken')) {
      change(run);
    }
  }

  @override
  String shown(Run run) => run.icon;
}

void main() {
  tearDown(cleanUp);

  final subjects = <String, Subject Function()>{
    'IconicMorphHero': HeroSubject.new,
    'IconicMorph': () => MorphSubject(shape: false),
    'IconicMorph.toggle': () => ToggleSubject(shape: false),
    'IconicShapeMorph': () => MorphSubject(shape: true),
    'IconicShapeMorph.toggle': () => ToggleSubject(shape: true),
    'IconicBlurSwap': SwapSubject.new,
    'IconicAnimatedIcon': IconSubject.new,
  };
  subjects.forEach((name, make) {
    testWidgets('$name keeps its word, whatever happens to it', (tester) async {
      final onError = FlutterError.onError!;
      final failures = <String>[];
      for (var number = first; number < first + runs; number++) {
        final run = Run(tester, number, make());
        FlutterError.onError = (details) {
          if ('${details.exception}'.contains('no such icon')) return;
          run.wrong.add('${details.exception}');
          // What nobody caught has to get to the framework, or it hangs.
          if (details.library != 'iconic_morph') onError(details);
        };
        try {
          await run.play();
          await tester.pumpWidget(const SizedBox());
        } finally {
          FlutterError.onError = onError;
        }
        run.remote.dispose();
        cleanUp();
        if (run.wrong.isNotEmpty) {
          failures.add('── run $number\n${run.log.join('\n')}\n→ ${run.wrong}');
        }
      }
      expect(failures.length, 0, reason: failures.take(3).join('\n\n'));
    }, timeout: const Timeout(Duration(minutes: 10)));
  });

  testWidgets('IconicMorphSequence never stops for good', (tester) async {
    final onError = FlutterError.onError!;
    for (var number = first; number < first + runs; number++) {
      final String? problem;
      try {
        problem = await _sequence(tester, math.Random(number), onError);
        await tester.pumpWidget(const SizedBox());
      } finally {
        FlutterError.onError = onError;
      }
      cleanUp();
      expect(problem, isNull, reason: 'run $number');
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}

/// Left alone after whatever has happened to it, a sequence goes round its list
/// in order, without the icons that cannot be shown.
Future<String?> _sequence(
  WidgetTester tester,
  math.Random random,
  FlutterExceptionHandler onError,
) async {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  final gate = Gate(inTime);
  final log = <String>[];
  Object? error;
  FlutterError.onError = (details) {
    if ('${details.exception}'.contains('no such icon')) return;
    error = details.exception;
    if (details.library != 'iconic_morph') onError(details);
  };

  List<String> aList() => [
    for (var i = random.nextInt(3) + 2; i > 0; i--)
      pick([...atOnce.keys, ...atOnce.keys, 'slow 1', 'slow 2', 'slow broken']),
  ];

  var icons = aList();
  var loop = true, autoplay = true, reduced = false, ticking = true;
  final intro = pick([null, const IconTrimDraw(duration: ms200)]);
  final idle = pick([null, const IconBreathe()]);
  Future<void> rebuild() => tester.pumpWidget(
    host(
      reduced: reduced,
      TickerMode(
        enabled: ticking,
        child: IconicMorphSequence(
          icons.map(Run.source).toList(),
          loop: loop,
          autoplay: autoplay,
          dwell: ms200,
          intro: intro,
          idleBuilder: (_) => idle,
          planFor: (_) => plan,
        ),
      ),
    ),
  );
  void note() => log.add(
    '$icons, loop $loop, autoplay $autoplay, reduced $reduced, '
    'ticking $ticking',
  );

  note();
  await rebuild();
  for (var i = 0; i < 25; i++) {
    switch (random.nextInt(100)) {
      case < 50:
        final ms = pick(const [1, 16, 50, 100, 199, 200, 201, 230]);
        log.add('… $ms ms');
        await tester.pump(Duration(milliseconds: ms));
        continue;
      case < 65:
        icons = aList();
      case < 70:
        autoplay = !autoplay;
      case < 75:
        loop = !loop;
      case < 80:
        reduced = !reduced;
      case < 85:
        ticking = !ticking;
      case < 95:
        final icon = pick(const ['slow 1', 'slow 2', 'slow broken']);
        log.add('$icon arrives');
        gate.open(icon);
        await tester.pump();
        continue;
      case _:
        log.add('hot reload');
        tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
        await tester.pump();
        continue;
    }
    note();
    await rebuild();
  }
  inTime.keys.forEach(gate.open);
  loop = autoplay = ticking = true;
  note();
  await rebuild();

  // The same icon twice in a row shows as one.
  final round = <String>[];
  for (final icon in icons.where((icon) => !icon.endsWith('broken'))) {
    final source = Run.source(icon);
    if (round.isEmpty || round.last != source) round.add(source);
  }
  if (round.length > 1 && round.last == round.first) round.removeLast();
  if (round.length < 2) return error?.toString();

  String asked() =>
      tester.widget<IconicMorphHero>(find.byType(IconicMorphHero)).icon;
  Future<List<String>> watch(int frames) async {
    final seen = <String>[asked()];
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (asked() != seen.last) seen.add(asked());
    }
    return seen;
  }

  await watch(70); // whatever was under way
  final seen = await watch(200);
  final inOrder = Iterable<int>.generate(round.length).any(
    (from) => Iterable<int>.generate(
      seen.length,
    ).every((i) => seen[i] == round[(from + i) % round.length]),
  );
  if (error != null) return '${log.join('\n')}\n→ $error';
  return inOrder && seen.length > 3
      ? null
      : '${log.join('\n')}\n→ it went $seen';
}
