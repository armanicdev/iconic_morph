// Films the pictures in the README: the package drawing itself, frame by frame,
// so they always show what it really does.
//
//   cd example && flutter test tool/media.dart
//
// It is a test only because that is what gives a script a Flutter engine to draw
// with. Packing the frames takes img2webp, from the `webp` package of apt or
// Homebrew.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph_example/effects.dart';
import 'package:iconic_morph_example/icons.dart';

const int _fps = 40;
const double _scale = 2; // pixels to the unit: sharp on a dense screen

const Color _ink = Color(0xFFE9EDF2);
const Color _quiet = Color(0xFF8A93A0);
const Color _paper = Color(0xFF11151B);
const Color _card = Color(0xFF1A2029);

/// The icons that come with the package, read from its folder: a test has no
/// asset bundle to speak of.
late final Map<String, IconGeometry> _bundled;

IconGeometry _icon(String icon) => _bundled[icon] ?? IconGeometry.peek(icon)!;

/// Paints itself at a moment, in seconds.
typedef Scene = void Function(Canvas canvas, double seconds);

void main() {
  testWidgets('media', (tester) async {
    await tester.runAsync(() async {
      final roboto = File(
        '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      );
      await (FontLoader('Roboto')
        ..addFont(roboto.readAsBytes().then(ByteData.sublistView))).load();
      _bundled = <String, IconGeometry>{
        for (final icon in MorphIcons.chain)
          icon: IconGeometry.parse(
            File(
              icon.replaceFirst('packages/iconic_morph/', '../'),
            ).readAsStringSync(),
          ),
      };
      await _film('states', const Size(800, 200), 4.8, _states());
      await _film('travel', const Size(800, 220), 5.4, _travel());
      await _film('effects', const Size(800, 400), _round, _effects());
    });
  }, timeout: const Timeout(Duration(minutes: 10)));
}

/// Draws [seconds] of [scene], and packs them into one looping picture.
Future<void> _film(String name, Size size, double seconds, Scene scene) async {
  final folder = Directory('build/media/$name');
  if (folder.existsSync()) folder.deleteSync(recursive: true);
  folder.createSync(recursive: true);
  final frames = <String>[];
  for (var i = 0; i < (seconds * _fps).round(); i++) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(_scale);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(20)),
      Paint()..color = _paper,
    );
    scene(canvas, i / _fps);
    final image = await recorder.endRecording().toImage(
      (size.width * _scale).round(),
      (size.height * _scale).round(),
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('${folder.path}/${'$i'.padLeft(4, '0')}.png')
      ..writeAsBytesSync(png!.buffer.asUint8List());
    frames.add(file.path);
  }
  final packed = await Process.run('img2webp', <String>[
    ...<String>['-loop', '0', '-lossless', '-m', '6', '-d', '${1000 ~/ _fps}'],
    ...frames,
    ...<String>['-o', '../doc/media/$name.webp'],
  ]);
  if (packed.exitCode != 0) throw StateError('img2webp: ${packed.stderr}');
}

/// Draws [painter] in a [side] square centred on [center].
void _at(Canvas canvas, Offset center, double side, CustomPainter painter) {
  canvas
    ..save()
    ..translate(center.dx - side / 2, center.dy - side / 2);
  painter.paint(canvas, Size.square(side));
  canvas.restore();
}

void _label(Canvas canvas, String text, Offset center) {
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: text,
      style: const TextStyle(fontFamily: 'Roboto', fontSize: 13, color: _quiet),
    ),
  )..layout();
  painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
}

/// Progress of something that starts at [from] and lasts [seconds].
double _since(double now, double from, double seconds) =>
    ((now - from) / seconds).clamp(0.0, 1.0);

// ── states: icons that turn on and off again ────────────────────────────────

Scene _states() {
  const pairs = <(String, String, String, Color)>[
    ('Menu', DemoIcons.menu, DemoIcons.close, _ink),
    ('Like', DemoIcons.heart, DemoIcons.heartSolid, rose),
    ('Mute', DemoIcons.bell, DemoIcons.bellOff, _ink),
    ('Play', DemoIcons.play, DemoIcons.pause, _ink),
    ('Theme', DemoIcons.sun, DemoIcons.moon, accent),
  ];
  const spec = ShapeMorphSpec();
  final morphs = <ShapeMorphGeometry>[
    for (final (_, off, on, _) in pairs)
      ShapeMorphGeometry.build(_icon(off), _icon(on), spec),
  ];
  return (canvas, now) {
    for (var i = 0; i < pairs.length; i++) {
      final center = Offset(400 + (i - 2) * 148, 100);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: 128, height: 148),
          const Radius.circular(18),
        ),
        Paint()..color = _card,
      );
      const beat = 0.5;
      final on = _since(now, 0.5 + 0.16 * i, beat);
      final off = _since(now, 2.9 + 0.16 * i, beat);
      final back = off > 0;
      _at(
        canvas,
        center - const Offset(0, 12),
        76,
        ShapeMorphPainter(
          geometry: morphs[i],
          spec: spec,
          animation: AlwaysStoppedAnimation<double>(back ? 1 - off : on),
          reverse: back,
          color: _ink,
          colorEnd: pairs[i].$4,
        ),
      );
      _label(canvas, pairs[i].$1, center + const Offset(0, 52));
    }
  };
}

// ── travel: one line becomes the next icon ──────────────────────────────────

Scene _travel() {
  const smile = IconMorphPlan(heroAnchor: Offset(12, 16));
  const plan = IconMorphPlan();
  final chains = <List<(String, IconMorphPlan)>>[
    <(String, IconMorphPlan)>[
      (MorphIcons.user, plan),
      (MorphIcons.face, smile),
      (MorphIcons.lock, plan),
    ],
    <(String, IconMorphPlan)>[
      (DemoIcons.shield, plan),
      (DemoIcons.check, plan),
      (DemoIcons.bell, plan),
    ],
    <(String, IconMorphPlan)>[
      (DemoIcons.heartSolid, plan),
      (DemoIcons.home, plan),
      (DemoIcons.gear, plan),
    ],
  ];
  const step = 1.8, flight = 0.95;
  final morphs = <List<MorphGeometry>>[
    for (final chain in chains)
      <MorphGeometry>[
        for (var k = 0; k < chain.length; k++)
          MorphGeometry.build(
            _icon(chain[k].$1),
            _icon(chain[(k + 1) % chain.length].$1),
            chain[(k + 1) % chain.length].$2,
          ),
      ],
  ];
  return (canvas, now) {
    for (var i = 0; i < chains.length; i++) {
      final k = (now / step).floor() % chains[i].length;
      _at(
        canvas,
        Offset(400 + (i - 1) * 230, 110),
        136,
        IconicMorphPainter(
          geom: morphs[i][k],
          plan: chains[i][(k + 1) % chains[i].length].$2,
          color: _ink,
          progress: AlwaysStoppedAnimation<double>(
            _since(now % step, 0.4 + 0.12 * i, flight),
          ),
        ),
      );
    }
  };
}

// ── effects: everything one icon can do ─────────────────────────────────────

const double _round = 3;

Scene _effects() => (canvas, now) {
  for (var i = 0; i < demos.length; i++) {
    final (:name, :icon, :effect, :color) = demos[i];
    final center = Offset(400 + (i % 6 - 2.5) * 124, 78 + (i ~/ 6) * 122);
    final beat = effect.duration.inMicroseconds / 1e6;
    final double t;
    if (effect.autoReverse) {
      t = 0.5 - 0.5 * math.cos(2 * math.pi * now / _round);
    } else if (effect.stillFrom < 1) {
      t = _since(now, 1.2, beat); // a blink, and then the wait
    } else if (effect.loops) {
      t = now / _round;
    } else {
      final played = _since(now, 0.3 + 0.07 * (i % 6) + 0.1 * (i ~/ 6), beat);
      t = played <= 0 ? effect.restValue : played;
    }
    _at(
      canvas,
      center - const Offset(0, 10),
      64,
      IconEffectPainter(
        effect: effect,
        geom: _icon(icon),
        color: color ?? _ink,
        progress: AlwaysStoppedAnimation<double>(t),
      ),
    );
    _label(canvas, name, center + const Offset(0, 42));
  }
};
