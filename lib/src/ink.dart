// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import 'dart:math' as math;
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

  /// This ink for a line that comes back to where it starts.
  ///
  /// Such a line has no ends, whatever its SVG says of them, until an effect opens
  /// it. That shows the least if they then look like its corners.
  Ink get forRing {
    final fitting = switch (join) {
      StrokeJoin.round => StrokeCap.round,
      StrokeJoin.miter => StrokeCap.square,
      StrokeJoin.bevel => StrokeCap.butt,
    };
    return _with(fitting, join);
  }

  /// This ink for a line that has no corners, until it becomes something that does.
  ///
  /// Those begin as the turn at its end, and have to look like that, or they would
  /// show at once.
  Ink get forBar =>
      withJoin(cap == StrokeCap.round ? StrokeJoin.round : StrokeJoin.bevel);

  /// This ink with other corners.
  Ink withJoin(StrokeJoin join) => _with(cap, join);

  Ink _with(StrokeCap cap, StrokeJoin join) =>
      cap == this.cap && join == this.join
          ? this
          : Ink(
            fill: fill,
            stroke: stroke,
            evenOdd: evenOdd,
            weight: weight,
            opacity: opacity,
            cap: cap,
            join: join,
          );

  /// Paints [path] as this ink says, faded to [alpha], in the colour and at the
  /// width of [pen].
  void paint(Canvas canvas, Path path, Paint pen, {double alpha = 1}) {
    final a = alpha * opacity;
    if (a <= 0) return;
    final width = pen.strokeWidth * weight;
    void draw(double alpha) {
      if (fill) {
        drawInk(canvas, path, pen, style: PaintingStyle.fill, alpha: alpha);
      }
      if (!stroke) return;
      drawInk(
        canvas,
        path,
        pen,
        style: PaintingStyle.stroke,
        alpha: alpha,
        width: width,
        cap: cap,
        join: join,
      );
    }

    if (!fill || !stroke || pen.color.a * a >= 1) return draw(a);
    // In translucent ink the inner half of the outline would show on the shape it
    // goes round. However sharp its corners, they reach no further than this.
    final room =
        pen.maskFilter == null ? path.getBounds().inflate(2 * width) : null;
    drawPartAsOne(canvas, room, pen, a, () => draw(1));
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
///
/// If any of it [mayBeBlurred], that has to be said.
void drawAsOne(
  Canvas canvas,
  double box,
  Color color,
  void Function(Color solid) draw, {
  bool mayBeBlurred = false,
}) {
  assert(!_together, 'lines that wait would miss the layer they belong in');
  canvas.saveLayer(
    roomFor(box),
    mayBeBlurred ? _fadingBlur(color.a) : _fading(color.a),
  );
  draw(color.withValues(alpha: 1));
  canvas.restore();
}

/// The same for a part that [draw] draws with [pen], at full strength, among those of
/// an icon. It comes out [alpha] as strong. None of it gets out of [room].
void drawPartAsOne(
  Canvas canvas,
  Rect? room,
  Paint pen,
  double alpha,
  void Function() draw,
) {
  _putDown(canvas, pen);
  final color = pen.color;
  final blendMode = pen.blendMode;
  canvas.saveLayer(room, _fading(color.a * alpha)..blendMode = blendMode);
  pen
    ..color = color.withValues(alpha: 1)
    ..blendMode = BlendMode.srcOver;
  draw();
  _putDown(canvas, pen);
  pen
    ..color = color
    ..blendMode = blendMode;
  canvas.restore();
}

/// The same for whatever [draw] draws with [pen] that is to come out [by] so much from
/// where it draws it.
void drawMoved(Canvas canvas, Paint pen, Offset by, void Function() draw) {
  if (by == Offset.zero) return draw();
  _putDown(canvas, pen);
  canvas
    ..save()
    ..translate(by.dx, by.dy);
  draw();
  _putDown(canvas, pen);
  canvas.restore();
}

/// Draws one thing as it turns into another where it is, neither of which gets out
/// of [room]: what [comes] and what [goes], each faint enough for the two to add
/// up.
///
/// Laid over each other, they would be darker along the edges they share, and the
/// lines of a small icon a good deal bolder on the way than at either end.
void dissolve(
  Canvas canvas,
  Rect room,
  Paint pen, {
  required void Function() comes,
  required void Function() goes,
}) {
  canvas.saveLayer(room, Paint());
  pen.blendMode = BlendMode.plus;
  comes();
  goes();
  pen.blendMode = BlendMode.srcOver;
  canvas.restore();
}

/// Room for whatever moves beyond a square of [box] units, and no more: a layer
/// costs by its area.
Rect roomFor(double box) => Rect.fromLTWH(0, 0, box, box).inflate(box / 2);

/// What to put a layer down with for it to come out at [alpha].
Paint _fading(double alpha) =>
    Paint()..color = Color.from(alpha: alpha, red: 0, green: 0, blue: 0);

/// The same for a layer that may hold nothing but something blurred.
///
/// Impeller saves itself a layer with a single thing in it, and has that thing fade
/// instead. It forgets that a blur cannot, which then comes out at full strength.
/// It does no such thing where the fading is left to a filter.
Paint _fadingBlur(double alpha) =>
    Paint()
      ..colorFilter = ColorFilter.matrix(<double>[
        ...<double>[1, 0, 0, 0, 0],
        ...<double>[0, 1, 0, 0, 0],
        ...<double>[0, 0, 1, 0, 0],
        ...<double>[0, 0, 0, alpha, 0],
      ]);

/// A blur of [sigma] on a canvas drawn at [scale] logical pixels to the unit, or
/// null when it comes to less than half a pixel of the screen.
///
/// The null matters. On the web a mask blur under a third of a pixel does not
/// come out sharp, it does not come out at all, so an animation that eased its
/// blur in and out would blink at both ends. And any sooner than it has to, the
/// null would show for what it is.
MaskFilter? blurOf(double sigma, double scale) =>
    sigma * scale * _screenRatio < 0.5
        ? null
        : MaskFilter.blur(BlurStyle.normal, sigma);

/// How many pixels a screen has to a logical one. A painter is not told which
/// screen it is for, so it is the coarsest there is that counts.
double get _screenRatio {
  var least = double.infinity;
  for (final view in PlatformDispatcher.instance.views) {
    least = math.min(least, view.devicePixelRatio);
  }
  return least.isFinite ? least : 1;
}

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
  if (alpha <= 0) return;
  if (style == PaintingStyle.stroke) {
    if ((width ?? pen.strokeWidth) < _noWidth) return;
    if (_waits(canvas, pen, alpha, width, cap, join)) {
      return _waiting.addPath(path, Offset.zero);
    }
  }
  _lay(canvas, path, pen, style, alpha, width, cap, join);
}

/// Fills what [shape] adds to a path, but for what each of [holes] does. However
/// those lie, beyond the edge or over each other, they take ink away and never add
/// any. What one of them adds must not lie over itself, though.
///
/// They are cut out of the canvas, for that costs a fraction of a layer to take
/// them out of.
void drawCut(
  Canvas canvas,
  Paint pen,
  void Function(Path path) shape,
  Iterable<void Function(Path path)> holes, {
  double alpha = 1,
}) {
  final whole = scratchPath();
  shape(whole);
  final room = whole.getBounds().inflate(1);
  canvas.save();
  for (final cut in holes) {
    _around
      ..reset()
      ..fillType = PathFillType.evenOdd
      ..addRect(room);
    cut(_around);
    canvas.clipPath(_around);
  }
  _lay(canvas, whole, pen, PaintingStyle.fill, alpha, null, null, null);
  canvas.restore();
}

final Path _around = Path();

void _lay(
  Canvas canvas,
  Path path,
  Paint pen,
  PaintingStyle style,
  double alpha,
  double? width,
  StrokeCap? cap,
  StrokeJoin? join,
) {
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
  if (alpha <= 0 || (width ?? pen.strokeWidth) < _noWidth) return;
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

/// The same for a line that is [t] of the way from one in the ink of [a] to one in
/// that of [b], on a square of [box] units.
///
/// There is nothing between two kinds of cap. So as it passes the middle, the line
/// with the one dissolves into the line with the other. A solid has no line, and so
/// no say in it.
void drawLineBetween(
  Canvas canvas,
  double box,
  Paint pen,
  Ink a,
  Ink b,
  double t,
  void Function(Path path) trace, {
  required double width,
  double alpha = 1,
}) {
  if (width < _noWidth) return;
  final before = a.stroke ? (a.cap, a.join) : null;
  final after = b.stroke ? (b.cap, b.join) : null;
  final from = before ?? after ?? (StrokeCap.round, StrokeJoin.round);
  final to = after ?? from;
  void line((StrokeCap, StrokeJoin) ends, double alpha) => drawLine(
    canvas,
    pen,
    trace,
    alpha: alpha,
    width: width,
    cap: ends.$1,
    join: ends.$2,
  );

  const start = 0.4, end = 0.6;
  final there = ((t - start) / (end - start)).clamp(0.0, 1.0);
  if (from == to || there <= 0) return line(from, alpha);
  if (there >= 1) return line(to, alpha);
  dissolve(
    canvas,
    roomFor(box),
    pen,
    comes: () => line(to, alpha * there),
    goes: () => line(from, alpha * (1 - there)),
  );
}

// ── drawing together ────────────────────────────────────────────────────────

/// The lines that wait for others to go down with, and how they are inked.
final Path _waiting = Path();
bool _together = false, _any = false;
double _width = 0;
double _alpha = 1;
StrokeCap _cap = StrokeCap.butt;
StrokeJoin _join = StrokeJoin.miter;

/// Runs [draw], and puts the lines of one ink that it draws with [pen] down as a
/// single stroke.
///
/// On their own the lines of an icon cost a draw each, and where two meet, the
/// soft edge of one lies over that of the other and shows. As one path they look
/// the way they do in the icon at rest.
///
/// Lines only wait for others that are as strong. Anything else is drawn at once,
/// which with everything in one colour comes to the same; for another colour, [dip]
/// the pen. And the canvas has to stay as it is: a line goes down under whatever
/// transform and clip there are by then.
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
  // What dissolves goes down in a layer of its own.
  if (!_together ||
      pen.maskFilter != null ||
      pen.blendMode != BlendMode.srcOver) {
    return false;
  }
  final w = width ?? pen.strokeWidth;
  final c = cap ?? pen.strokeCap;
  final j = join ?? pen.strokeJoin;
  if (_any && (w != _width || alpha != _alpha || c != _cap || j != _join)) {
    _putDown(canvas, pen);
  }
  _any = true;
  _width = w;
  _alpha = alpha;
  _cap = c;
  _join = j;
  return true;
}

void _putDown(Canvas canvas, Paint pen) {
  if (!_any) return;
  _lay(
    canvas,
    _waiting,
    pen,
    PaintingStyle.stroke,
    _alpha,
    _width,
    _cap,
    _join,
  );
  _wipe();
}

void _wipe() {
  _any = false;
  _waiting.reset();
}
