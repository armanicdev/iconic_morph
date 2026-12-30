import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'render.dart';

const Duration ms100 = Duration(milliseconds: 100);
const Duration ms200 = Duration(milliseconds: 200);

/// Something a designer might hand over by mistake.
const String nothing = '<svg viewBox="0 0 24 24"><text>A</text></svg>';

/// Forgets every icon, and every rule a test has made for them.
void cleanUp() {
  IconGeometry.evict();
  IconGeometry.resolver = null;
  IconAnimations.reset();
}

/// Puts [child] on screen, with reduced motion asked for if it is to be, and
/// [color] around it.
Widget host(
  Widget child, {
  bool reduced = false,
  Color color = const Color(0xFF000000),
}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduced),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: IconTheme(
      data: IconThemeData(color: color),
      child: Center(child: child),
    ),
  ),
);

/// The painter showing right now.
T painter<T extends CustomPainter>(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byType(CustomPaint)).painter! as T;

/// Whether there is nothing to see.
bool isBlank(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byType(CustomPaint)).painter == null;

/// The picture in place of a morph that cannot be shown, not yet or not at all.
IconImage standIn(WidgetTester tester) =>
    tester.widget<IconImage>(find.bySubtype<IconImage>());

/// Where the clock of the one icon on screen stands.
double progress(WidgetTester tester) => switch (painter<CustomPainter>(
  tester,
)) {
  final IconEffectPainter p => p.progress.value,
  final IconicMorphPainter p => p.progress.value,
  final ShapeMorphPainter p => p.animation.value,
  final other => throw StateError('$other has no progress'),
};

/// [icon] standing still.
CustomPainter stillPainter(String icon) => still(IconGeometry.parse(icon));

/// How far what is on screen is from [icon] standing still.
Future<double> offFrom(WidgetTester tester, String icon) async {
  final now = await inkOf(tester, painter(tester));
  return now.differenceFrom(await inkOf(tester, stillPainter(icon)));
}

/// What the last frame left on screen, whatever has been set in motion since.
/// The icon has to be inside a [RepaintBoundary] with [key].
Future<Ink> screenOf(
  WidgetTester tester,
  GlobalKey key, {
  double pixelRatio = 4,
}) async {
  final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    // What it holds is the point here, rather than what it would paint now.
    // ignore: invalid_use_of_protected_member
    final layer = box.layer! as OffsetLayer;
    final image = await layer.toImage(
      Offset.zero & box.size,
      pixelRatio: pixelRatio,
    );
    final data = (await image.toByteData())!;
    final cells = Float64List(image.width * image.height);
    for (var i = 0; i < cells.length; i++) {
      cells[i] = data.getUint8(4 * i + 3) / 255;
    }
    final ink = Ink(image.width, cells);
    image.dispose();
    return ink;
  }))!;
}

/// An effect that does nothing but take its time.
class Still extends IconEffect with IconEffectEquality {
  const Still({this.duration = ms200, this.loops = false, this.id = 0});

  @override
  final Duration duration;
  @override
  final bool loops;
  final int id;
  @override
  double get restValue => 0.5;
  @override
  List<Object?> get props => [duration, loops, id];
  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) => geom.paint(canvas, paint);
}

/// Holds every icon named `slow…` back until told to let go of it. There will
/// never be one of a name that ends in `broken`.
class Gate {
  /// The icons are drawn with these [lines], and otherwise all alike.
  Gate([Map<String, String> lines = const {}]) {
    IconGeometry.resolver = (icon) async {
      if (!icon.startsWith('slow')) return null;
      await _of(icon).future;
      if (icon.endsWith('broken')) throw StateError('no such icon');
      final line = lines[icon] ?? 'M4 12h16';
      return (viewBox: 24.0, isFill: false, pathData: [line]);
    };
  }

  final Map<String, Completer<void>> _waiting = {};

  Completer<void> _of(String icon) => _waiting[icon] ??= Completer<void>();

  /// Whether [icon] has been let go of.
  bool isOpen(String icon) => _of(icon).isCompleted;

  void open(String icon) {
    if (!isOpen(icon)) _of(icon).complete();
  }
}
