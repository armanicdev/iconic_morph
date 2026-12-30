import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

/// A picture reduced to how dark each pixel is: 0 blank, 1 solid ink.
final class Ink {
  Ink(this.width, this._cells);

  final int width;
  final Float64List _cells;

  int get height => _cells.length ~/ width;

  double at(int x, int y) => _cells[y * width + x];

  /// Total ink, in whole pixels.
  double get amount => _cells.fold(0, (sum, v) => sum + v);

  /// How dark the darkest pixel is.
  double get darkest => _cells.fold(0, math.max);

  /// The box around everything at least half inked.
  Rect get bounds {
    var left = width, top = height, right = 0, bottom = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (at(x, y) < 0.5) continue;
        left = math.min(left, x);
        top = math.min(top, y);
        right = math.max(right, x + 1);
        bottom = math.max(bottom, y + 1);
      }
    }
    return right == 0
        ? Rect.zero
        : Rect.fromLTRB(
          left.toDouble(),
          top.toDouble(),
          right.toDouble(),
          bottom.toDouble(),
        );
  }

  /// How much ink there is in one picture and not in the other, in whole pixels.
  double distanceFrom(Ink other) {
    var sum = 0.0;
    for (var i = 0; i < _cells.length; i++) {
      sum += (_cells[i] - other._cells[i]).abs();
    }
    return sum;
  }

  /// How many pixels are inked in one picture and not in the other, whatever the edges
  /// of the lines make of it.
  int placesOff(Ink other) {
    var n = 0;
    for (var i = 0; i < _cells.length; i++) {
      if ((_cells[i] - other._cells[i]).abs() > 0.5) n++;
    }
    return n;
  }

  /// How different two pictures are, as a share of the ink in the fuller one.
  double differenceFrom(Ink other) =>
      distanceFrom(other) / math.max(1, math.max(amount, other.amount));
}

/// Runs [painter] on a [px] square canvas, or one of [size], and measures how
/// much it covered.
Future<Ink> inkOf(
  WidgetTester tester,
  CustomPainter painter, {
  double px = 96,
  Size? size,
}) async {
  final box = size ?? Size.square(px);
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), box);
  final picture = recorder.endRecording();
  return (await tester.runAsync(() async {
    final image = await picture.toImage(box.width.ceil(), box.height.ceil());
    final data = (await image.toByteData())!;
    final cells = Float64List(image.width * image.height);
    for (var i = 0; i < cells.length; i++) {
      cells[i] = data.getUint8(4 * i + 3) / 255;
    }
    final ink = Ink(image.width, cells);
    image.dispose();
    picture.dispose();
    return ink;
  }))!;
}

/// How much of what [at] paints changes at once, at the most: over each of the
/// stretches in which it changes a lot, halved until that is no time at all.
Future<double> worstJump(
  WidgetTester tester,
  CustomPainter Function(double t) at,
) async {
  const steps = 40, stretches = 8;
  final frames = <Ink>[
    for (var i = 0; i <= steps; i++) await inkOf(tester, at(i / steps)),
  ];
  final changes = <(double, int)>[
    for (var i = 0; i < steps; i++)
      (frames[i + 1].differenceFrom(frames[i]), i),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  var worst = 0.0;
  for (final (change, i) in changes.take(stretches)) {
    var from = i / steps, to = (i + 1) / steps, most = change;
    var a = frames[i], c = frames[i + 1];
    for (var k = 0; k < 14 && most > worst; k++) {
      final half = (from + to) / 2;
      final b = await inkOf(tester, at(half));
      final early = b.differenceFrom(a), late = c.differenceFrom(b);
      most = math.max(early, late);
      if (early > late) {
        (to, c) = (half, b);
      } else {
        (from, a) = (half, b);
      }
    }
    worst = math.max(worst, most);
  }
  return worst;
}

const Color black = Color(0xFF000000);

/// [effect] on [geometry] at progress [t].
CustomPainter effectAt(
  IconEffect effect,
  IconGeometry geometry,
  double t, {
  Color color = black,
}) => IconEffectPainter(
  effect: effect,
  geom: geometry,
  color: color,
  progress: AlwaysStoppedAnimation<double>(t),
);

/// Whatever [draw] puts on an icon's grid.
class Drawing extends CustomPainter {
  const Drawing(this.draw);

  final void Function(Canvas canvas) draw;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.shortestSide / IconGeometry.grid);
    draw(canvas);
  }

  @override
  bool shouldRepaint(Drawing old) => true;
}

/// [painter], faded to [alpha] as a whole: what translucent ink is to look like.
class Faded extends CustomPainter {
  const Faded(this.painter, this.alpha);

  final CustomPainter painter;
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.saveLayer(
      null,
      Paint()..color = Color.from(alpha: alpha, red: 0, green: 0, blue: 0),
    );
    painter.paint(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(Faded old) => true;
}

/// An icon standing still.
CustomPainter still(
  IconGeometry geometry, {
  double? strokeWidth,
  Color color = black,
}) => _Still(geometry, strokeWidth, color);

class _Still extends CustomPainter {
  _Still(this.geometry, this.strokeWidth, this.color);

  final IconGeometry geometry;
  final double? strokeWidth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.shortestSide / geometry.viewBox);
    geometry.paint(canvas, geometry.pen(color, strokeWidth));
  }

  @override
  bool shouldRepaint(_Still old) => true;
}

/// Icons that between them use everything the engine draws.
abstract final class Icons {
  static const String menu =
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" '
      'stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M4 6h16M4 12h16M4 18h16"/></svg>';

  static const String close =
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" '
      'stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M18 6 6 18M6 6l12 12"/></svg>';

  /// An outline and, below, the same shape filled.
  static const String heart =
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" '
      'stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M12 20.5C5 14.5 3 11.5 3 8.25A4.75 4.75 0 0 1 12 6a4.75 4.75 0 '
      '0 1 9 2.25c0 3.25-2 6.25-9 12.25Z"/></svg>';

  static const String heartSolid =
      '<svg viewBox="0 0 24 24" fill="currentColor">'
      '<path d="M12 21C5 15 2.25 11.75 2.25 8.25A5.5 5.5 0 0 1 12 4.9a5.5 5.5 0 '
      '0 1 9.75 3.35c0 3.5-2.75 6.75-9.75 12.75Z"/></svg>';

  /// A silhouette with a hole in it.
  static const String ring =
      '<svg viewBox="0 0 24 24"><path fill="currentColor" fill-rule="evenodd" '
      'd="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm0 5a5 5 0 1 1 0 10 5 5 0 0 1 '
      '0-10Z"/></svg>';

  /// A light shape under a full-strength line.
  static const String duotone =
      '<svg viewBox="0 0 24 24"><path fill="currentColor" opacity=".25" '
      'd="M4 6h16v12H4Z"/><path fill="none" stroke="currentColor" '
      'stroke-width="2" d="M4 6h16v12H4Z"/></svg>';

  /// A solid with an outline of its own, and a line across both.
  static const String outlined =
      '<svg viewBox="0 0 24 24" fill="currentColor" stroke="currentColor" '
      'stroke-width="2" stroke-linejoin="round"><path d="M5 8h14v11H5Z"/>'
      '<path fill="none" stroke-linecap="round" d="M9 12V5h6v7"/></svg>';

  /// Drawn with primitives rather than paths, in a group that is moved.
  static const String primitives =
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" '
      'stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
      '<g transform="translate(1 0)"><rect x="3" y="4" width="16" height="16" '
      'rx="2"/><circle cx="11" cy="12" r="3"/><line x1="7" y1="2" x2="7" '
      'y2="6"/></g></svg>';

  static const Map<String, String> all = <String, String>{
    'menu': menu,
    'close': close,
    'heart': heart,
    'heartSolid': heartSolid,
    'ring': ring,
    'duotone': duotone,
    'outlined': outlined,
    'primitives': primitives,
  };
}
