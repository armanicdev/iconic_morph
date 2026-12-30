import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'icon_geometry.dart';

/// Moves [canvas] onto an icon's own box of [box] units, centred in whatever
/// room the widget was given. Call it inside a save.
void layOnBox(Canvas canvas, Size size, double box) {
  final side = size.shortestSide;
  final dx = (size.width - side) / 2, dy = (size.height - side) / 2;
  if (dx != 0 || dy != 0) canvas.translate(dx, dy);
  canvas.scale(side / box);
}

/// How large an icon is when it is given no size: whatever the [IconTheme]
/// around it says, or 24.
double ambientSize(BuildContext context) => IconTheme.of(context).size ?? 24;

/// The colour an icon takes when it is given none: that of the [IconTheme] or of
/// the text around it, whichever is set closer by, or black where neither is.
///
/// Flutter says `currentColor` in both ways. A button or a bar colours the icons
/// in it through the one; on a plain page, or in a run of text, only the other
/// has anything to say.
Color ambientInk(BuildContext context) {
  final text =
      context
          .dependOnInheritedWidgetOfExactType<DefaultTextStyle>()
          ?.style
          .color;
  final icons = context.dependOnInheritedWidgetOfExactType<IconTheme>()?.data;
  if (icons != null &&
      (text == null ||
          _depthOf<IconTheme>(context) > _depthOf<DefaultTextStyle>(context))) {
    final IconThemeData(:color, :opacity) = icons.resolve(context);
    if (color != null) return color.withValues(alpha: color.a * (opacity ?? 1));
  }
  return text ?? const Color(0xFF000000);
}

int _depthOf<T extends InheritedWidget>(BuildContext context) =>
    context.getElementForInheritedWidgetOfExactType<T>()?.depth ?? -1;

/// A square icon drawn by [painter], announced as an image called [label].
///
/// An [isolated] one repaints on its own layer, so an animation never drags the
/// screen around it into every frame.
Widget iconCanvas(
  BuildContext context, {
  required double? size,
  required CustomPainter? painter,
  required String? label,
  bool isolated = true,
}) {
  Widget child = CustomPaint(
    size: Size.square(size ?? ambientSize(context)),
    painter: painter,
  );
  if (isolated) child = RepaintBoundary(child: child);
  return iconLabel(label, child);
}

/// [child], announced as an image called [label] if there is one.
Widget iconLabel(String? label, Widget child) =>
    label == null ? child : Semantics(label: label, image: true, child: child);

/// Tells the widget inspector which [icons] a widget shows, by the names of its
/// properties, and how.
void describeIcons(
  DiagnosticPropertiesBuilder properties,
  Map<String, String?> icons, {
  required double? size,
  required Color? color,
  required double? strokeWidth,
  required String? label,
}) {
  icons.forEach((name, icon) {
    // Markup would fill the window, and says little to anyone who reads it.
    final short = icon != null && isMarkup(icon) ? '<svg>' : icon;
    properties.add(StringProperty(name, short, defaultValue: null));
  });
  properties
    ..add(DoubleProperty('size', size, defaultValue: null))
    ..add(ColorProperty('color', color, defaultValue: null))
    ..add(DoubleProperty('strokeWidth', strokeWidth, defaultValue: null))
    ..add(StringProperty('semanticLabel', label, defaultValue: null));
}

/// Tells it where a morph stands: whether it is on, or which way it plays.
void describeMorph(
  DiagnosticPropertiesBuilder properties, {
  required bool isToggle,
  required bool back,
  required double? scrub,
}) =>
    properties
      ..add(
        isToggle
            ? FlagProperty('isOn', value: !back, ifTrue: 'on', ifFalse: 'off')
            : FlagProperty('reverse', value: back, ifTrue: 'backwards'),
      )
      ..add(DoubleProperty('scrub', scrub, defaultValue: null));
