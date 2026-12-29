/// The SVG path reader behind `iconic_morph`, on its own.
///
/// It turns the value of a `<path d="…">` attribute into moveTo / lineTo /
/// cubicTo / close calls on a sink of yours. Relative coordinates, smooth and
/// quadratic curves and elliptical arcs all arrive as absolute lines and cubics.
/// Pure Dart: no Flutter, no `dart:ui`, no dependencies.
///
/// ```dart
/// import 'dart:ui';
/// import 'package:iconic_morph/svg.dart';
///
/// class ToPath extends SvgPathSink {
///   ToPath(this.path);
///   final Path path;
///   @override void moveTo(double x, double y) => path.moveTo(x, y);
///   @override void lineTo(double x, double y) => path.lineTo(x, y);
///   @override void cubicTo(double x1, double y1, double x2, double y2,
///       double x3, double y3) => path.cubicTo(x1, y1, x2, y2, x3, y3);
///   @override void close() => path.close();
/// }
///
/// final path = Path();
/// parseSvgPathData('M4 12A8 8 0 0 1 20 12', ToPath(path));
/// ```
///
/// Kept apart from the main library so that code which only wants the reader
/// does not bring the animations with it.
library;

export 'src/svg/svg_path.dart' show SvgPathSink, parseSvgPathData;
