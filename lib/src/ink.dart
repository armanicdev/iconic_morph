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
    if (!stroke) return;
    drawInk(
      canvas,
      path,
      pen,
      style: PaintingStyle.stroke,
      alpha: a,
      width: pen.strokeWidth * weight,
      cap: cap,
      join: join,
    );
  }

  /// Strokes what [trace] adds to a path with this ink's own pen, [weight]
  /// scaling its width. The opacity is the caller's to apply.
  void line(
    Canvas canvas,
    Paint pen,
    void Function(Path path) trace, {
    double alpha = 1,
    double weight = 1,
  }) => drawLine(
    canvas,
    pen,
    trace,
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

/// The width below which a line is not drawn. A width of 0 stands for a hairline
/// to a canvas, and to some rasterizers so does one of next to nothing.
const double _noWidth = 1e-3;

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
  if (alpha <= 0 || width != null && width < _noWidth) return;
  if (style == PaintingStyle.stroke &&
      _waits(canvas, pen, alpha, width, cap, join)) {
    return _waiting.addPath(path, Offset.zero);
  }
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

/// Strokes the line that [trace] adds to a path, as [drawInk] would.
void drawLine(
  Canvas canvas,
  Paint pen,
  void Function(Path path) trace, {
  double alpha = 1,
  double? width,
  StrokeCap? cap,
  StrokeJoin? join,
}) {
  if (alpha <= 0 || width != null && width < _noWidth) return;
  if (_waits(canvas, pen, alpha, width, cap, join)) return trace(_waiting);
  final line = scratchPath();
  trace(line);
  drawInk(
    canvas,
    line,
    pen,
    style: PaintingStyle.stroke,
    alpha: alpha,
    width: width,
    cap: cap,
    join: join,
  );
}

// ── drawing together ────────────────────────────────────────────────────────

/// The lines that wait for others to go down with, and how they are inked.
final Path _waiting = Path();
bool _together = false, _any = false;
double _width = 0;
StrokeCap _cap = StrokeCap.butt;
StrokeJoin _join = StrokeJoin.miter;

/// Runs [draw], and puts the lines of one ink that it draws with [pen] down as a
/// single stroke.
///
/// On their own the lines of an icon cost a draw each, and where two meet, the
/// soft edge of one lies over that of the other and shows. As one path they look
/// the way they do in the icon at rest.
///
/// Only lines at full strength wait for each other. Anything else is drawn at
/// once, which with everything in one colour comes to the same; for another
/// colour, [dip] the pen. And the canvas has to stay as it is: a line goes down
/// under whatever transform and clip there are by then.
void drawTogether(Canvas canvas, Paint pen, void Function() draw) {
  assert(!_together, 'lines are being drawn together already');
  _together = true;
  try {
    draw();
    _putDown(canvas, pen);
  } finally {
    _together = false;
    if (_any) _wipe();
  }
}

/// Gives [pen] another [color], once the lines that wait for this one are down.
void dip(Canvas canvas, Paint pen, Color color) {
  // A paint keeps its colour with half the digits, so it is not quite the one it
  // was given.
  bool near(double a, double b) => (a - b).abs() < 1e-4;
  final now = pen.color;
  if (near(now.a, color.a) &&
      near(now.r, color.r) &&
      near(now.g, color.g) &&
      near(now.b, color.b) &&
      now.colorSpace == color.colorSpace) {
    return;
  }
  _putDown(canvas, pen);
  pen.color = color;
}

/// Whether a line of this ink is to be added to those that wait, which are put
/// down first if they are of another.
bool _waits(
  Canvas canvas,
  Paint pen,
  double alpha,
  double? width,
  StrokeCap? cap,
  StrokeJoin? join,
) {
  if (!_together || alpha < 1 || pen.maskFilter != null) return false;
  final w = width ?? pen.strokeWidth;
  final c = cap ?? pen.strokeCap;
  final j = join ?? pen.strokeJoin;
  if (_any && (w != _width || c != _cap || j != _join)) _putDown(canvas, pen);
  _any = true;
  _width = w;
  _cap = c;
  _join = j;
  return true;
}

void _putDown(Canvas canvas, Paint pen) {
  if (!_any) return;
  _together = false;
  drawInk(
    canvas,
    _waiting,
    pen,
    style: PaintingStyle.stroke,
    width: _width,
    cap: _cap,
    join: _join,
  );
  _together = true;
  _wipe();
}

void _wipe() {
  _any = false;
  _waiting.reset();
}
