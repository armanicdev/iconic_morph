/// @docImport 'morph_hero.dart';
/// @docImport 'shape_morph.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_canvas.dart';
import '../icon_contour.dart';
import '../icon_controller.dart';
import '../icon_geometry.dart';
import '../icon_image.dart';
import '../ink.dart';
import '../playback.dart';
import '../projection_3d.dart';
import '../stroke_taper.dart';
import 'morph_geometry.dart';
import 'morph_plan.dart';

/// Morphs one icon into another as a single travelling line.
///
/// A real line of the first icon lifts off, flies across and settles as a real
/// line of the second, while the rest of the one undraws and the rest of the
/// other draws itself on. What the two have in common stays where it is.
///
/// Made for icons that have little in common; for two that share most of their
/// drawing, see [IconicShapeMorph]. For an icon that changes with your state, see
/// [IconicMorphHero].
///
/// ```dart
/// IconicMorph('assets/icons/user.svg', 'assets/icons/lock.svg', size: 48)
/// ```
///
/// [IconMorphPlan] says which lines travel and how. Under reduced motion the
/// second icon is simply shown.
class IconicMorph extends StatefulWidget {
  /// Morphs [from] into [to]. Each is the path of an SVG asset, or SVG markup
  /// itself.
  const IconicMorph(
    this.from,
    this.to, {
    super.key,
    this.plan = const IconMorphPlan(),
    this.size,
    this.color,
    this.controller,
    this.autoplay = true,
    this.reverse = false,
    this.timeScale = 1,
    this.scrub,
    this.strokeWidth,
    this.semanticLabel,
    this.debugTangents = false,
    this.motionBlur = false,
    this.onEnd,
  }) : assert(timeScale > 0, 'timeScale is how many times slower to play'),
       _isToggle = false;

  /// An icon with two states: [off], and [on] while [isOn] is true. It morphs
  /// whenever that changes, and turns round in mid-air if it changes back.
  ///
  /// ```dart
  /// IconicMorph.toggle(
  ///   off: 'assets/icons/search.svg',
  ///   on: 'assets/icons/close.svg',
  ///   isOn: searching,
  /// )
  /// ```
  const IconicMorph.toggle({
    super.key,
    required String off,
    required String on,
    required bool isOn,
    this.plan = const IconMorphPlan(),
    this.size,
    this.color,
    this.timeScale = 1,
    this.strokeWidth,
    this.semanticLabel,
    this.motionBlur = false,
    this.onEnd,
  }) : assert(timeScale > 0, 'timeScale is how many times slower to play'),
       from = off,
       to = on,
       reverse = !isOn,
       autoplay = false,
       controller = null,
       scrub = null,
       debugTangents = false,
       _isToggle = true;

  /// Morphs one piece of SVG markup into another. The same as the main
  /// constructor, for code that wants to say so.
  const IconicMorph.svg(
    this.from,
    this.to, {
    super.key,
    this.plan = const IconMorphPlan(),
    this.size,
    this.color,
    this.controller,
    this.autoplay = true,
    this.reverse = false,
    this.timeScale = 1,
    this.scrub,
    this.strokeWidth,
    this.semanticLabel,
    this.debugTangents = false,
    this.motionBlur = false,
    this.onEnd,
  }) : assert(timeScale > 0, 'timeScale is how many times slower to play'),
       _isToggle = false;

  /// The icon to start from.
  final String from;

  /// The icon to end on.
  final String to;

  /// How to get there.
  final IconMorphPlan plan;

  /// Width and height, in logical pixels, or null for the size the surrounding
  /// [IconTheme] sets: 24, unless something says otherwise.
  final double? size;

  /// The colour the icons are tinted. Null takes it from what surrounds them: the
  /// [IconTheme] or the [DefaultTextStyle], whichever is closer.
  final Color? color;

  /// Plays the morph from outside. Stopping plays it back to the icon it starts
  /// from.
  final IconicAnimatedIconController? controller;

  /// Whether to morph as soon as both icons are ready. Otherwise the first one
  /// waits for [controller].
  final bool autoplay;

  /// Whether to play the morph backwards: the same flight in reverse, from [to]
  /// to [from].
  ///
  /// Changing this on a morph that is already on screen turns it round from
  /// wherever it is. One that is only waiting for [controller] shows the icon it
  /// would now set off from. For an icon that stands for a state, see
  /// [IconicMorph.toggle].
  final bool reverse;

  final bool _isToggle;

  /// How many times slower than real time to play.
  final double timeScale;

  /// Holds the morph at this point, 0..1, instead of playing it: for a slider,
  /// a scroll position or a drag.
  ///
  /// Set back to null it carries on from there: to its end, or without
  /// [autoplay] back to the icon it waits on.
  final double? scrub;

  /// Stroke width on a 24-unit box. Null takes the width each SVG was drawn
  /// with, easing from one to the other.
  final double? strokeWidth;

  /// What a screen reader calls the icon.
  final String? semanticLabel;

  /// Shows which way the line is heading, in red, and where it is trailing
  /// from, in blue. For tuning a plan.
  final bool debugTangents;

  /// Whether the travelling line blurs with its speed.
  final bool motionBlur;

  /// Called each time a play reaches its end, though not one that was stopped
  /// or started over. Under reduced motion, or where one of the icons cannot be
  /// loaded, it is called when the play would have ended.
  final VoidCallback? onEnd;

  @override
  State<IconicMorph> createState() => _IconicMorphState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    describeIcons(
      properties,
      <String, String?>{'from': from, 'to': to},
      size: size,
      color: color,
      strokeWidth: strokeWidth,
      label: semanticLabel,
    );
    describeMorph(properties, isToggle: _isToggle, back: reverse, scrub: scrub);
  }
}

class _IconicMorphState extends State<IconicMorph>
    with
        SingleTickerProviderStateMixin<IconicMorph>,
        IconRequests<IconicMorph>,
        MotionPreference<IconicMorph>,
        IconPlayback<IconicMorph>,
        TwoWayPlayback<IconicMorph> {
  /// The morph on screen and the plan it was made with. New ones wait for their
  /// icons.
  MorphGeometry? _geometry;
  late IconMorphPlan _plan = widget.plan;

  @override
  List<String> iconsOf(IconicMorph widget) => <String>[widget.from, widget.to];
  @override
  IconicAnimatedIconController? remoteOf(IconicMorph widget) =>
      widget.controller;
  @override
  bool autoplayOf(IconicMorph widget) => widget.autoplay;
  @override
  VoidCallback? get onEnd => widget.onEnd;
  @override
  Duration get clockDuration => _plan.duration * widget.timeScale;
  @override
  bool isBackwards(IconicMorph widget) => widget.reverse;
  @override
  bool get isToggle => widget._isToggle;
  @override
  double? scrubOf(IconicMorph widget) => widget.scrub;

  @override
  bool take(List<IconGeometry>? icons) {
    _geometry = null;
    _plan = widget.plan;
    clock.duration = clockDuration;
    if (icons == null) return false;
    try {
      _geometry = MorphGeometry.build(icons[0], icons[1], _plan);
      return true;
    } on ArgumentError catch (error, stack) {
      reportBrokenIcons(iconsOf(widget), error, stack);
      return false;
    }
  }

  @override
  void changed(IconicMorph old) {
    if (old.plan != widget.plan) retake();
    super.changed(old);
  }

  @override
  Widget build(BuildContext context) {
    final geometry = _geometry;
    final color = widget.color ?? ambientInk(context);
    if (geometry == null) {
      return ListenableBuilder(
        listenable: clock,
        builder:
            (context, _) => IconStandIn(
              isFar ? widget.to : widget.from,
              size: widget.size,
              color: color,
              strokeWidth: widget.strokeWidth,
              semanticLabel: widget.semanticLabel,
            ),
      );
    }
    final scrub = widget.scrub;
    return iconCanvas(
      context,
      size: widget.size,
      label: widget.semanticLabel,
      painter: IconicMorphPainter(
        geom: geometry,
        plan: _plan,
        color: color,
        reverse: mirrored,
        strokeWidth: widget.strokeWidth,
        debugTangents: widget.debugTangents,
        motionBlur: widget.motionBlur,
        progress: scrub == null ? clock : AlwaysStoppedAnimation<double>(scrub),
      ),
    );
  }
}

/// Paints a [MorphGeometry], repainting as [progress] moves. [IconicMorph]
/// manages one for you; use it in a [CustomPaint] to drive a morph with your
/// own clock.
class IconicMorphPainter extends CustomPainter {
  /// Paints [geom] at the moment [progress] says.
  IconicMorphPainter({
    required this.geom,
    required this.plan,
    required this.color,
    required this.progress,
    this.reverse = false,
    this.debugTangents = false,
    this.strokeWidth,
    this.motionBlur = false,
  }) : super(repaint: progress);

  /// The morph to paint.
  final MorphGeometry geom;

  /// The plan it was built with, for its timing.
  final IconMorphPlan plan;

  /// The colour the icons are tinted.
  final Color color;

  /// The clock: 0 is the first icon, 1 the second, whichever way it runs.
  final Animation<double> progress;

  /// Whether the clock is running backwards, so that the line still sets off
  /// fast and settles slowly in the direction it is seen to move.
  final bool reverse;

  /// See [IconicMorph.debugTangents].
  final bool debugTangents;

  /// Stroke width on a 24-unit box, or null for the icons' own.
  final double? strokeWidth;

  /// See [IconicMorph.motionBlur].
  final bool motionBlur;

  /// Blur at top speed, as a sigma in viewBox units.
  static const double _blurMax = 0.9;

  /// The share of the timeline an undraw may take. Room enough to see the line
  /// pull back at full strength before it starts to dissolve, and still be gone
  /// before the other icon assembles.
  static const double _trimExitWindow = 0.45;

  /// The same for a fade or a shrink, which only has to get out of the way.
  static const double _fadeExitWindow = 0.18;

  /// The share of that window spent staggering the pieces, so a sun's rays or a
  /// menu's bars peel off one after another.
  static const double _exitStagger = 0.45;

  /// How small a piece gets as it scales in or out.
  static const double _smallest = 0.35;

  /// How long a filled shape takes to drain to the outline that travels, and
  /// the point from which the one it becomes floods back in.
  static const double _drainedBy = 0.22;
  static const double _floodsFrom = 0.72;

  late final Paint _pen = geom.from.pen(color)..style = PaintingStyle.stroke;

  /// What pieces that change their size do it about.
  Offset get _middle => Offset(geom.viewBox / 2, geom.viewBox / 2);

  /// Where along the route the line's tail and head are at time [t].
  ///
  /// The end in front sets off first, by [IconMorphPlan.headLead], and the other
  /// catches up, so the line stretches out over the flight. On the way back it is
  /// the tail that is in front.
  (double, double) _reach(double t) {
    final gone = reverse ? 1 - t : t;
    final ahead = plan.curve.at((gone * plan.headLead).clamp(0.0, 1.0));
    final behind = plan.curve.at(gone);
    final flight = geom.lTot - geom.lSrc;
    final (tail, head) =
        reverse
            ? (geom.sEntry * (1 - ahead), geom.lTot - flight * behind)
            : (geom.sEntry * behind, geom.lSrc + flight * ahead);
    // On a curve that goes too far and comes back, the end behind would overtake
    // the one in front, and a short line be gone for a while.
    final least = math.min(geom.lSrc, geom.lTot - geom.sEntry);
    final start = tail.clamp(0.0, geom.lTot - least);
    return (start, math.max(head, start + least));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value.clamp(0.0, 1.0);
    final box = geom.viewBox;
    canvas.save();
    layOnBox(canvas, size, box);
    if (t <= 0 || t >= 1) {
      // At either end it is simply that icon, drawn as that icon is.
      final icon = t <= 0 ? geom.from : geom.to;
      icon.paint(canvas, icon.pen(color, strokeWidth));
    } else {
      _pen.strokeWidth =
          strokeWidth ??
          geom.from.strokeWidth +
              (geom.to.strokeWidth - geom.from.strokeWidth) * t;
      final scale = size.shortestSide / box;
      if (color.a < 1) {
        drawAsOne(canvas, box, color, mayBeBlurred: motionBlur, (solid) {
          _pen.color = solid;
          _paintFlight(canvas, t, scale);
        });
      } else {
        _paintFlight(canvas, t, scale);
      }
    }
    if (debugTangents) _paintHeadings(canvas, t);
    canvas.restore();
  }

  void _paintFlight(Canvas canvas, double t, double scale) =>
      drawTogether(canvas, _pen, () {
        geom.paintStill(
          canvas,
          _pen,
          t,
          reverse ? 1 - plan.curve.at(1 - t) : plan.curve.at(t),
        );
        _paintLeaving(canvas, t);
        if (geom.travels) _paintTraveller(canvas, t, scale);
        _paintArriving(canvas, t);
      });

  // ── the line that travels ─────────────────────────────────────────────────

  void _paintTraveller(Canvas canvas, double t, double scale) {
    final source = geom.sourceHero, target = geom.targetHero;
    // A solid drains to an outline, the outline flies, and the other end's
    // solid floods in where it lands. One with no line of its own to send draws
    // it as it drains, and loses it again as it floods.
    final drained =
        source.ink.fill ? MorphGeometry.smooth01(t / _drainedBy) : 1.0;
    final flooded =
        target.ink.fill
            ? MorphGeometry.smooth01((t - _floodsFrom) / (1 - _floodsFrom))
            : 0.0;
    if (drained < 1) source.paint(canvas, _pen, alpha: 1 - drained);
    if (flooded > 0) target.paint(canvas, _pen, alpha: flooded);

    double weightOf(IconPiece p) => p.isFill ? 1 : p.ink.weight;
    var width =
        _pen.strokeWidth *
        (weightOf(source) + (weightOf(target) - weightOf(source)) * t);
    if (source.isFill) width *= drained;
    if (target.isFill) width *= 1 - flooded;

    if (motionBlur) {
      _pen.maskFilter = blurOf(_blurMax * 4 * t * (1 - t), scale);
    }
    final (tail, head) = _reach(t);
    final (before, after) = geom.inks;
    drawLineBetween(
      canvas,
      geom.viewBox,
      _pen,
      before,
      after,
      t,
      (path) => geom.route.appendRange(path, tail, head),
      alpha: source.opacity + (target.opacity - source.opacity) * t,
      width: width,
    );
    _pen.maskFilter = null;
  }

  // ── what leaves ───────────────────────────────────────────────────────────

  void _paintLeaving(Canvas canvas, double t) {
    final pieces = geom.srcRest;
    final n = pieces.length;
    if (n == 0) return;
    final window = math.min(
      plan.headFade,
      plan.exit == MorphExit.trim ? _trimExitWindow : _fadeExitWindow,
    );
    final step = n <= 1 ? 0.0 : window * _exitStagger / (n - 1);
    for (var i = 0; i < n; i++) {
      final start = step * i;
      final gone = _smoothstep(start, window, t);
      if (gone >= 1) continue;
      if (gone <= 0) {
        pieces[i].paint(canvas, _pen);
        continue;
      }
      switch (plan.exit) {
        case MorphExit.trim:
          _undraw(canvas, pieces[i], gone, start, window, t);
        case MorphExit.fade:
          pieces[i].paint(canvas, _pen, alpha: 1 - gone);
        case MorphExit.scale:
          pieces[i].paintScaled(
            canvas,
            _pen,
            _middle,
            1 - (1 - _smallest) * gone,
            alpha: 1 - gone,
          );
      }
    }
  }

  /// Pulls [piece] back along its own length, dissolving it before what is left
  /// is short enough to look like a dot.
  void _undraw(
    Canvas canvas,
    IconPiece piece,
    double gone,
    double start,
    double window,
    double t,
  ) {
    final length = piece.length;
    final width = _pen.strokeWidth;
    // The moment the ink stops being a line is a point in this piece's
    // progress, and progress is smoothstepped. Mapped back through the inverse
    // it is a point in time, which is what makes the fade below last as long as
    // it says it does.
    final horizon =
        (window - start) *
        StrokeTaper.unSmooth(StrokeTaper.dotHorizon(length, width));
    final alpha = StrokeTaper.dissolve(t - start, horizon, 1 - plan.exitFade);
    final weight = StrokeTaper.exitWeight(
      prog: gone,
      start: plan.exitTaper,
      floor: plan.taperFloor,
      visibleLength: length * (1 - gone),
      fullLength: length,
      strokeWidth: width,
    );
    if (alpha <= 0 || weight * width <= StrokeTaper.kVanish) return;
    piece.paintRange(canvas, _pen, 0, 1 - gone, alpha: alpha, weight: weight);
  }

  // ── what arrives ──────────────────────────────────────────────────────────

  void _paintArriving(Canvas canvas, double t) {
    final pieces = geom.flips;
    final n = pieces.length;
    if (n == 0) return;
    // There is a line to wait for only if one travels.
    final first = geom.travels ? plan.flipStart : 0.0;
    final spread = math.max(0.0, 1 - first) * 0.5;
    final step = n <= 1 ? 0.0 : plan.flipStagger.clamp(0.0, spread / (n - 1));

    for (var i = 0; i < n; i++) {
      final piece = pieces[i];
      final start = first + step * i;
      if (t <= start) continue;
      final local = (t - start) / (1 - start);
      final e = IconicEase.arrive.at(local);
      switch (plan.assemble) {
        case MorphAssemble.trim:
          final length = piece.length;
          piece.paintRange(
            canvas,
            _pen,
            0,
            e,
            alpha: StrokeTaper.emerge(local, plan.assembleFade),
            weight: StrokeTaper.entryWeight(
              local: local,
              end: plan.assembleTaper,
              floor: plan.taperFloor,
              drawnLength: length * e,
              fullLength: length,
              strokeWidth: _pen.strokeWidth,
            ),
          );
        case MorphAssemble.flip3d:
          piece.paintThrough(
            canvas,
            Projector3D(
              perspective: plan.perspective,
            ).viewAt(Projector3D.kEdgeOnEntryAngle * (1 - e), geom.viewBox / 2),
            _pen,
            alpha: Curves.easeOut.at(local),
          );
        case MorphAssemble.scale:
          piece.paintScaled(
            canvas,
            _pen,
            _middle,
            _smallest + (1 - _smallest) * e,
            alpha: Curves.easeOut.at(local),
          );
      }
    }
  }

  static double _smoothstep(double a, double b, double x) =>
      b <= a ? (x < a ? 0.0 : 1.0) : MorphGeometry.smooth01((x - a) / (b - a));

  // ── debugging ─────────────────────────────────────────────────────────────

  void _paintHeadings(Canvas canvas, double t) {
    const probe = 4.0;
    final (tail, head) = _reach(t);
    void mark(double at, double way, Color color) {
      final p = geom.pointAt(at);
      final pen =
          Paint()
            ..color = color
            ..strokeWidth = 0.4
            ..strokeCap = StrokeCap.round;
      canvas
        ..drawLine(p, p + geom.tangentAt(at) * way, pen)
        ..drawCircle(p, 0.6, pen);
    }

    mark(head, probe, const Color(0xFFFF3B30));
    mark(tail, -probe, const Color(0xFF0A84FF));
  }

  @override
  bool shouldRepaint(IconicMorphPainter old) =>
      !identical(old.geom, geom) ||
      old.plan != plan ||
      old.color != color ||
      old.reverse != reverse ||
      old.strokeWidth != strokeWidth ||
      old.debugTangents != debugTangents ||
      old.motionBlur != motionBlur ||
      // A stopped animation never notifies, so a new value has to show here.
      old.progress.value != progress.value;
}
