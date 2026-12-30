// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:ui';

/// How one part of an icon is inked, as its SVG authored it. Colour is not in
/// here: the engine tints the whole glyph with one.
final class Ink {
  const Ink({
    this.fill = false,
    this.stroke = true,
    this.evenOdd = false,
    this.weight = 1,
    this.opacity = 1,
    this.cap = StrokeCap.round,
    this.join = StrokeJoin.round,
  });

  /// Whether the interior is painted.
  final bool fill;

  /// Whether the outline is.
  final bool stroke;

  /// Whether the interior follows the even-odd rule rather than winding.
  final bool evenOdd;

  /// Line width relative to the icon's own.
  final double weight;

  /// Authored opacity.
  final double opacity;

  final StrokeCap cap;
  final StrokeJoin join;

  PathFillType get fillType =>
      evenOdd ? PathFillType.evenOdd : PathFillType.nonZero;

  /// Paints [path] as this ink says, faded to [alpha], in the colour and at the
  /// width of [pen].
  void paint(Canvas canvas, Path path, Paint pen, {double alpha = 1}) {
    final a = alpha * opacity;
    if (fill) drawInk(canvas, path, pen, style: PaintingStyle.fill, alpha: a);
    if (stroke) line(canvas, path, pen, alpha: a);
  }

  /// Strokes [path] with this ink's own pen, [weight] scaling its width. The
  /// opacity is the caller's to apply.
  void line(
    Canvas canvas,
    Path path,
    Paint pen, {
    double alpha = 1,
    double weight = 1,
  }) => drawInk(
    canvas,
    path,
    pen,
    style: PaintingStyle.stroke,
    alpha: alpha,
    width: pen.strokeWidth * this.weight * weight,
    cap: cap,
    join: join,
  );

  @override
  bool operator ==(Object other) =>
      other is Ink &&
      other.fill == fill &&
      other.stroke == stroke &&
      other.evenOdd == evenOdd &&
      other.weight == weight &&
      other.opacity == opacity &&
      other.cap == cap &&
      other.join == join;

  @override
  int get hashCode =>
      Object.hash(fill, stroke, evenOdd, weight, opacity, cap, join);
}

/// Draws on a square of [box] units whatever [draw] does with an opaque version
/// of [color], and fades that to [color] as a whole.
///
/// Drawn straight in translucent ink, lines would show through each other where
/// they cross, and an outline through the shape it goes round.
void drawAsOne(
  Canvas canvas,
  double box,
  Color color,
  void Function(Color solid) draw,
) {
  canvas.saveLayer(
    // Room for whatever moves beyond the box, and no more: a layer costs by its
    // area.
    Rect.fromLTWH(0, 0, box, box).inflate(box / 2),
    Paint()..color = Color.from(alpha: color.a, red: 0, green: 0, blue: 0),
  );
  draw(color.withValues(alpha: 1));
  canvas.restore();
}

/// A blur of [sigma] on a canvas drawn at [scale] pixels to the unit, or null
/// when it comes to less than half a pixel.
///
/// The null matters. On the web a mask blur under a third of a pixel does not
/// come out sharp, it does not come out at all, so an animation that eased its
/// blur in and out would blink at both ends.
MaskFilter? blurOf(double sigma, double scale) =>
    sigma * scale < 0.5 ? null : MaskFilter.blur(BlurStyle.normal, sigma);

final Path _scratch = Path();

/// An empty path to build this draw call's geometry in.
///
/// Always the same object, wiped: a path is copied into the picture when it is
/// drawn, so one is enough for every icon on screen and no frame has to create
/// and later collect native objects. Draw it before asking for the next one.
Path scratchPath() => _scratch..reset();

/// Draws [path] with [pen] restyled for the occasion, then puts the pen back.
///
/// The canvas copies a paint's settings as it records, so borrowing the one the
/// painter already holds costs a few writes where a copy would cost an object.
void drawInk(
  Canvas canvas,
  Path path,
  Paint pen, {
  required PaintingStyle style,
  double alpha = 1,
  double? width,
  StrokeCap? cap,
  StrokeJoin? join,
}) {
  if (alpha <= 0) return;
  final oldStyle = pen.style;
  final oldWidth = pen.strokeWidth;
  final oldCap = pen.strokeCap;
  final oldJoin = pen.strokeJoin;
  final oldColor = alpha < 1 ? pen.color : null;

  if (style != oldStyle) pen.style = style;
  if (width != null && width != oldWidth) pen.strokeWidth = width;
  if (cap != null && cap != oldCap) pen.strokeCap = cap;
  if (join != null && join != oldJoin) pen.strokeJoin = join;
  if (oldColor != null) {
    pen.color = oldColor.withValues(alpha: oldColor.a * alpha);
  }

  canvas.drawPath(path, pen);

  if (style != oldStyle) pen.style = oldStyle;
  if (width != null && width != oldWidth) pen.strokeWidth = oldWidth;
  if (cap != null && cap != oldCap) pen.strokeCap = oldCap;
  if (join != null && join != oldJoin) pen.strokeJoin = oldJoin;
  if (oldColor != null) pen.color = oldColor;
}
