// What an animated icon costs on the machine this runs on: the time the UI
// thread spends painting one of them for one frame, and the time it takes to read
// an SVG and to work out a morph, which happens once.
//
//   cd example
//   flutter create .
//   flutter run --release -t tool/benchmark.dart
//
// Only a release build says anything true. A frame at 120 Hz has 8,300 µs.
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph_example/effects.dart';
import 'package:iconic_morph_example/icons.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await IconGeometry.precache(MorphIcons.chain);
  final results = _run();
  results.forEach(debugPrint);
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: SafeArea(
        child: SingleChildScrollView(
          child: Text(
            results.join('\n'),
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              color: Color(0xFFE9EDF2),
            ),
          ),
        ),
      ),
    ),
  );
}

List<String> _run() {
  String row(String name, double micros) =>
      '${name.padRight(24)}${micros.toStringAsFixed(2).padLeft(9)} µs';

  final user = IconGeometry.peek(MorphIcons.user)!;
  final face = IconGeometry.peek(MorphIcons.face)!;
  final outline = IconGeometry.peek(DemoIcons.heart)!;
  final solid = IconGeometry.peek(DemoIcons.heartSolid)!;
  const plan = IconMorphPlan();
  const spec = ShapeMorphSpec();
  // The same morph is worked out only once, so ask for a new one every time.
  var asked = 0;
  double another() => 1e-9 * asked++;

  return <String>[
    'once',
    row('read an SVG', _time(20, (_) => IconGeometry.parse(DemoIcons.bellOff))),
    row(
      'plan a morph',
      _time(
        20,
        (_) => MorphGeometry.build(
          user,
          face,
          IconMorphPlan(flipStart: plan.flipStart + another()),
        ),
      ),
    ),
    row(
      'plan a shape morph',
      _time(
        20,
        (_) => ShapeMorphGeometry.build(
          outline,
          solid,
          ShapeMorphSpec(stagger: spec.stagger + another()),
        ),
      ),
    ),
    '',
    'every frame',
    for (final (:name, :icon, :effect, color: _) in demos)
      row(
        name,
        _painted(
          (clock) => IconEffectPainter(
            effect: effect,
            geom: IconGeometry.peek(icon)!,
            color: accent,
            progress: clock,
          ),
        ),
      ),
    row(
      'Morph',
      _painted(
        (clock) => IconicMorphPainter(
          geom: MorphGeometry.build(user, face, plan),
          plan: plan,
          color: accent,
          progress: clock,
        ),
      ),
    ),
    row(
      'Shape morph',
      _painted(
        (clock) => ShapeMorphPainter(
          geometry: ShapeMorphGeometry.build(outline, solid, spec),
          spec: spec,
          color: accent,
          animation: clock,
        ),
      ),
    ),
  ];
}

/// Microseconds to paint one frame, taken over a whole play, on top of what an
/// empty picture costs just before and just after.
double _painted(CustomPainter Function(Animation<double> clock) make) {
  const frames = 60;
  double cost(List<CustomPainter> painters) => _time(4 * frames, (i) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (painters.isNotEmpty) {
      painters[i % frames].paint(canvas, const Size.square(96));
    }
    recorder.endRecording().dispose();
  });

  final before = cost(const <CustomPainter>[]);
  final whole = cost(<CustomPainter>[
    for (var i = 0; i < frames; i++)
      make(AlwaysStoppedAnimation<double>((i + 0.5) / frames)),
  ]);
  return whole - (before + cost(const <CustomPainter>[])) / 2;
}

/// Microseconds [body] takes, in the median of many rounds of [calls]: neither
/// the luckiest round nor the one the rest of the system got in the way of.
double _time(int calls, void Function(int i) body) {
  final each = <double>[];
  final watch = Stopwatch();
  for (var round = 0; round < 41; round++) {
    watch
      ..reset()
      ..start();
    for (var i = 0; i < calls; i++) {
      body(i);
    }
    each.add(watch.elapsedMicroseconds / calls);
  }
  each.sort();
  return each[each.length ~/ 2];
}
