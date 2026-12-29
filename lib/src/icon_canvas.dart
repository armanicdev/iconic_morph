import 'package:flutter/widgets.dart';

/// Moves [canvas] onto an icon's own box of [box] units, centred in whatever
/// room the widget was given. Call it inside a save.
void layOnBox(Canvas canvas, Size size, double box) {
  final side = size.shortestSide;
  final dx = (size.width - side) / 2, dy = (size.height - side) / 2;
  if (dx != 0 || dy != 0) canvas.translate(dx, dy);
  canvas.scale(side / box);
}

/// The colour an icon takes when it is given none: that of the text around it,
/// as `currentColor` would be, or black where there is none.
Color ambientInk(BuildContext context) =>
    DefaultTextStyle.of(context).style.color ?? const Color(0xFF000000);

/// A square icon drawn by [painter], announced as an image called [label].
///
/// An [isolated] one repaints on its own layer, so an animation never drags the
/// screen around it into every frame.
Widget iconCanvas({
  required double size,
  required CustomPainter? painter,
  required String? label,
  bool isolated = true,
}) {
  Widget child = CustomPaint(size: Size.square(size), painter: painter);
  if (isolated) child = RepaintBoundary(child: child);
  if (label == null) return child;
  return Semantics(label: label, image: true, child: child);
}
