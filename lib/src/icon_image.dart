/// @docImport 'animated_icon.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'icon_canvas.dart';
import 'icon_geometry.dart';
import 'playback.dart';

/// An SVG icon, standing still.
///
/// It draws the same geometry with the same pen as every animation in this
/// package, so an [IconicAnimatedIcon] at rest and an [IconImage] of the same
/// icon are the same picture.
///
/// ```dart
/// IconImage.asset('assets/icons/menu.svg', size: 32)
/// IconImage.svg('<svg viewBox="0 0 24 24">…</svg>', color: Colors.indigo)
/// ```
class IconImage extends StatefulWidget {
  /// An icon from the asset bundle, a manifest or a resolver. Loaded once and
  /// remembered.
  const IconImage.asset(
    String this.asset, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth,
    this.semanticLabel,
  }) : svg = null;

  /// An icon from SVG markup. Ready on the first frame.
  const IconImage.svg(
    String this.svg, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth,
    this.semanticLabel,
  }) : asset = null;

  /// The asset path, for [IconImage.asset].
  final String? asset;

  /// The markup, for [IconImage.svg].
  final String? svg;

  /// Width and height, in logical pixels, or null for the size the surrounding
  /// [IconTheme] sets: 24, unless something says otherwise.
  final double? size;

  /// The colour the icon is tinted. Null takes it from what surrounds it: the
  /// [IconTheme] or the [DefaultTextStyle], whichever is closer.
  final Color? color;

  /// Stroke width on a 24-unit box, or null for the width the SVG was drawn
  /// with.
  final double? strokeWidth;

  /// What a screen reader calls the icon. Null leaves it out, which suits an
  /// icon that sits next to its own label.
  final String? semanticLabel;

  @override
  State<IconImage> createState() => _IconImageState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    describeIcons(
      properties,
      <String, String?>{'asset': asset, 'svg': svg},
      size: size,
      color: color,
      strokeWidth: strokeWidth,
      label: semanticLabel,
    );
  }
}

/// An [IconImage] in place of a motion that cannot be shown, not yet or not at
/// all. If there is something wrong with the icon, that is for the motion to say.
class IconStandIn extends IconImage {
  /// Stands in with an icon from the asset bundle, a manifest or a resolver.
  const IconStandIn(
    super.asset, {
    super.key,
    super.size,
    super.color,
    super.strokeWidth,
    super.semanticLabel,
  }) : super.asset();
}

class _IconImageState extends State<IconImage> with IconRequests<IconImage> {
  IconGeometry? _geometry;

  String get _icon => widget.svg ?? widget.asset!;

  @override
  void initState() {
    super.initState();
    reloadIcons();
  }

  @override
  void didUpdateWidget(IconImage old) {
    super.didUpdateWidget(old);
    if (old.asset != widget.asset || old.svg != widget.svg) reloadIcons();
  }

  @override
  void reloadIcons() {
    // Until the new icon is ready the old one stays up: a frame of the wrong
    // icon goes unnoticed, a frame of nothing is a flicker.
    final ready = requestIcons(
      <String>[_icon],
      (loaded) => setState(() => _geometry = loaded.single),
      whenBroken: () => setState(() => _geometry = null),
      quietly: widget is IconStandIn,
    );
    if (ready != null) _geometry = ready.single;
  }

  @override
  Widget build(BuildContext context) {
    final geometry = _geometry;
    return iconCanvas(
      context,
      size: widget.size,
      label: widget.semanticLabel,
      isolated: false,
      painter:
          geometry == null
              ? null
              : StillIconPainter(
                geometry: geometry,
                color: widget.color ?? ambientInk(context),
                strokeWidth: widget.strokeWidth,
              ),
    );
  }
}

/// Paints an icon at rest.
class StillIconPainter extends CustomPainter {
  /// Paints [geometry] in [color].
  const StillIconPainter({
    required this.geometry,
    required this.color,
    this.strokeWidth,
  });

  /// The icon.
  final IconGeometry geometry;

  /// Its colour.
  final Color color;

  /// Its stroke width, or null for its own.
  final double? strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    layOnBox(canvas, size, geometry.viewBox);
    geometry.paint(canvas, geometry.pen(color, strokeWidth));
    canvas.restore();
  }

  @override
  bool shouldRepaint(StillIconPainter old) =>
      !identical(old.geometry, geometry) ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}
