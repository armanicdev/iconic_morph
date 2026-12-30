/// @docImport 'icon_effect.dart';
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

import 'icon_contour.dart';
import 'ink.dart';
import 'polybezier.dart';
import 'projection_3d.dart';
import 'svg/svg_icon.dart';
import 'svg/svg_path.dart';

/// Supplies an icon's geometry from your own store: the type of
/// [IconGeometry.resolver].
///
/// `pathData` holds the raw `d` attributes of the icon's `<path>` elements,
/// `viewBox` the edge of its square box, and `isFill` marks a filled silhouette
/// rather than a stroked outline. Return null for an icon you do not have and
/// it is loaded as an SVG asset instead.
typedef IconGeometryResolver =
    Future<({double viewBox, bool isFill, List<String> pathData})?> Function(
      String asset,
    );

/// An icon, parsed and measured: the input to every [IconEffect].
///
/// Whatever box the SVG was drawn on, its geometry is laid out on a 24-unit
/// grid ([grid]), so a stroke width, a travel distance or an anchor point means
/// the same thing for an icon from a 16, 24, 256 or 512 unit set, and any two
/// icons can become each other.
///
/// Wherever a widget or a method here takes an icon as a [String], that is
/// either the path of an SVG asset or SVG markup itself.
class IconGeometry {
  /// Geometry you built yourself, on a square box with an edge of [viewBox]. It is
  /// laid out on the [grid] like any other. Icons normally come from [load] or
  /// [parse].
  IconGeometry({
    required Path path,
    required List<IconContour> contours,
    required double viewBox,
    required bool isFill,
    double strokeWidth = 2,
  }) : this._own(
         _onGrid(path, contours, grid / viewBox),
         isFill: isFill,
         strokeWidth: strokeWidth * grid / viewBox,
       );

  IconGeometry._own(
    (Path, List<IconContour>) drawing, {
    required this.isFill,
    required this.strokeWidth,
  }) : path = drawing.$1,
       contours = drawing.$2,
       strokeCap = StrokeCap.round,
       strokeJoin = StrokeJoin.round,
       _shapes = <_Shape>[
         _Shape(
           isFill ? const Ink(fill: true, stroke: false) : const Ink(),
           drawing.$2,
         ),
       ],
       _layers = null;

  IconGeometry._({
    required this.path,
    required this.contours,
    required this.isFill,
    required this.strokeWidth,
    required this.strokeCap,
    required this.strokeJoin,
    required List<_Shape> shapes,
    required List<_Shape>? layers,
  }) : _shapes = shapes,
       _layers = layers;

  static (Path, List<IconContour>) _onGrid(
    Path path,
    List<IconContour> contours,
    double k,
  ) =>
      k == 1
          ? (path, contours)
          : (
            path.transform(
              Float64List(16)
                ..[0] = k
                ..[5] = k
                ..[10] = 1
                ..[15] = 1,
            ),
            <IconContour>[for (final c in contours) c.scaled(k)],
          );

  /// The edge of the box every icon is laid out on.
  static const double grid = 24;

  /// Every line of the icon as one path, curves intact. For an icon of plain
  /// strokes, or a single silhouette, drawing this is drawing the icon; [paint]
  /// does it properly for any icon.
  final Path path;

  /// Every line of the icon, in document order.
  final List<IconContour> contours;

  /// The icon's independently movable parts, in paint order.
  late final List<IconPiece> pieces = <IconPiece>[
    for (final shape in _shapes)
      if (shape.ink.fill)
        ..._figures(shape.contours, shape.ink)
      else
        for (final c in shape.contours) _pieceOf(<IconContour>[c], shape.ink),
  ];

  /// What each shape of the source drew.
  final List<_Shape> _shapes;

  /// Edge of the square box the geometry sits on, which is [grid] for every icon.
  double get viewBox => grid;

  /// Whether the icon is a filled silhouette with no stroked line in it.
  final bool isFill;

  /// The stroke width the SVG was drawn with, on the [grid]. Where it names a
  /// stroke but no width, that is 1 unit of the SVG's own box, as SVG has it, and
  /// where it names neither it is 2 on the grid.
  final double strokeWidth;

  /// How the SVG ends its lines.
  final StrokeCap strokeCap;

  /// How the SVG joins them.
  final StrokeJoin strokeJoin;

  /// Runs of the icon that take one draw each, or null when [path] is enough.
  final List<_Shape>? _layers;

  /// Total arc length of [contours]: the budget of a continuous draw-on.
  late final double totalLength = contours.fold(0, (sum, c) => sum + c.length);

  /// [pieces] ranked from the top of the icon down, by where they balance.
  late final List<IconPiece> piecesTopDown = _ranked(
    pieces,
    (a, b) => a.centroid.dy.compareTo(b.centroid.dy),
  );

  static List<T> _ranked<T>(List<T> items, int Function(T, T) compare) {
    // Dart's sort is not stable, and two pieces level with each other should
    // keep the order they were drawn in.
    final order = List<int>.generate(items.length, (i) => i)..sort((a, b) {
      final d = compare(items[a], items[b]);
      return d != 0 ? d : a.compareTo(b);
    });
    return <T>[for (final i in order) items[i]];
  }

  /// A pen for drawing this icon: its own caps and joins, in [color], with
  /// lines [strokeWidth] wide or as wide as the SVG drew them.
  Paint pen(Color color, [double? strokeWidth]) =>
      Paint()
        ..color = color
        ..style = _style
        ..strokeWidth = strokeWidth ?? this.strokeWidth
        ..strokeCap = strokeCap
        ..strokeJoin = strokeJoin;

  /// Paints the settled icon with [pen], faded to [alpha]: fills filled,
  /// strokes stroked, each at its authored weight and opacity. A translucent
  /// pen fades the icon as a whole.
  ///
  /// The pen is borrowed and handed back as it was.
  void paint(Canvas canvas, Paint pen, {double alpha = 1}) {
    final layers = _layers;
    if (layers == null) {
      return drawInk(canvas, path, pen, style: _style, alpha: alpha);
    }
    final color = pen.color;
    if (alpha <= 0 || color.a <= 0) return;
    void paintLayers() {
      for (final layer in layers) {
        layer.paint(canvas, pen);
      }
    }

    if (color.a * alpha >= 1) return paintLayers();
    if (!showsThrough) {
      pen.color = color.withValues(alpha: color.a * alpha);
      paintLayers();
    } else {
      drawAsOne(canvas, viewBox, color.withValues(alpha: color.a * alpha), (
        solid,
      ) {
        pen.color = solid;
        paintLayers();
      });
    }
    pen.color = color;
  }

  /// Whether translucent ink would show one part of the icon through another.
  late final bool _showsThrough = () {
    for (var i = 0; i < pieces.length; i++) {
      if (pieces[i].ink.fill && pieces[i].ink.stroke) return true;
      final reach = pieces[i].bounds.inflate(strokeWidth);
      for (var j = i + 1; j < pieces.length; j++) {
        if (reach.overlaps(pieces[j].bounds)) return true;
      }
    }
    return false;
  }();

  late final bool _endsAlike = pieces.every((p) => p.ink.cap == strokeCap);

  late final bool _fadesAsOne =
      showsThrough || pieces.any((piece) => piece.ink.fill);

  PaintingStyle get _style =>
      isFill ? PaintingStyle.fill : PaintingStyle.stroke;

  // ── loading ───────────────────────────────────────────────────────────────

  static final Map<(String, double), IconGeometry> _cache =
      <(String, double), IconGeometry>{};
  static final Map<(String, double), Future<IconGeometry>> _loading =
      <(String, double), Future<IconGeometry>>{};

  /// Icons read from markup, the one asked for last at the end. An app has only
  /// so many assets, but markup may be made up as it goes, a gauge for every
  /// value, say. So only the latest are kept, and any other is read again.
  static final Map<(String, double), IconGeometry> _markup =
      <(String, double), IconGeometry>{};
  static const int _mostMarkup = 256;

  static IconGeometryResolver? _resolver;
  static Future<Map<String, Object?>>? _manifest;
  static String? _manifestAsset;

  /// Clears the cache. It otherwise lives as long as the process; call this in
  /// a test's tearDown so geometry does not leak between cases, or after
  /// changing where icons come from.
  static void evict() {
    _cache.clear();
    _markup.clear();
    _loading.clear();
    _manifest = null;
  }

  /// Where every SVG that an icon names is read from, and a manifest as well: the
  /// app's own assets, unless you set it to something else. Do so once at startup,
  /// before any icon paints.
  ///
  /// ```dart
  /// IconGeometry.bundle = NetworkAssetBundle(Uri.parse('https://example.com/'));
  /// ```
  static AssetBundle bundle = rootBundle;

  /// Supplies the paths of an icon from a store of your own. Set it once at
  /// startup, before any icon paints.
  ///
  /// ```dart
  /// IconGeometry.resolver = (icon) async {
  ///   final e = myStore[icon];
  ///   if (e == null) return null; // fall back to the SVG asset
  ///   return (viewBox: e.viewBox, isFill: e.isFill, pathData: e.paths);
  /// };
  /// ```
  ///
  /// Paths are all it can supply. Their lines are drawn 2 wide with round ends,
  /// whatever the SVG said of them, and at full opacity. If what you have is
  /// SVGs, set [bundle] instead.
  static IconGeometryResolver? get resolver => _resolver;

  static set resolver(IconGeometryResolver? value) {
    _resolver = value;
    _manifestAsset = null;
    _manifest = null;
  }

  /// Reads icons from a baked manifest instead of parsing their SVGs. Call it
  /// once at startup, before any icon paints:
  ///
  /// ```dart
  /// void main() {
  ///   WidgetsFlutterBinding.ensureInitialized();
  ///   IconGeometry.useManifest('assets/icons.json');
  ///   runApp(const MyApp());
  /// }
  /// ```
  ///
  /// [manifestAsset] is the JSON that `dart run iconic_morph:bake` writes. An
  /// icon missing from it is loaded as an SVG asset, so a partial manifest
  /// works. Replaces any [resolver].
  static void useManifest(String manifestAsset) {
    _resolver = null;
    _manifestAsset = manifestAsset;
    _manifest = null;
  }

  /// The icon if it is ready now, else null.
  ///
  /// SVG markup is always ready: it is parsed on the spot, and the latest few
  /// hundred are remembered. An asset is ready once [load] has finished with it,
  /// which is why a widget shows on its first frame every time after the first.
  static IconGeometry? peek(String icon, {double sampleStep = 0.6}) {
    final key = (icon, sampleStep);
    if (!isMarkup(icon)) return _cache[key];
    final geometry = _markup.remove(key) ?? parse(icon, sampleStep: sampleStep);
    if (_markup.length >= _mostMarkup) _markup.remove(_markup.keys.first);
    return _markup[key] = geometry;
  }

  /// Loads, parses and caches an icon.
  ///
  /// However many widgets ask for the same icon at once, it is read and parsed
  /// one time. A failure is not remembered, so the next request tries again.
  static Future<IconGeometry> load(String icon, {double sampleStep = 0.6}) {
    final key = (icon, sampleStep);
    try {
      final hit = peek(icon, sampleStep: sampleStep);
      if (hit != null) return Future<IconGeometry>.value(hit);
    } on FormatException catch (error, stack) {
      return Future<IconGeometry>.error(error, stack);
    }
    final pending = _loading[key];
    if (pending != null) return pending;

    late final Future<IconGeometry> mine;
    mine = _read(icon, sampleStep).then(
      (geometry) {
        // evict() may have run meanwhile; a load it cancelled must not put
        // stale geometry back.
        if (identical(_loading[key], mine)) {
          _cache[key] = geometry;
          _loading.remove(key);
        }
        return geometry;
      },
      onError: (Object error, StackTrace stack) {
        if (identical(_loading[key], mine)) _loading.remove(key);
        Error.throwWithStackTrace(error, stack);
      },
    );
    return _loading[key] = mine;
  }

  /// Loads [icons] ahead of time, so the widgets that show them have their
  /// geometry on the first frame.
  ///
  /// ```dart
  /// await IconGeometry.precache([MorphIcons.user, 'assets/icons/menu.svg']);
  /// ```
  ///
  /// One that cannot be loaded or read is reported the way a missing image is,
  /// and does not keep the others, or the app, waiting.
  static Future<void> precache(Iterable<String> icons) =>
      Future.wait(<Future<void>>[
        for (final icon in icons)
          load(icon).then<void>(
            (_) {},
            onError: (Object error, StackTrace stack) {
              reportBrokenIcons(<String>[icon], error, stack);
            },
          ),
      ]);

  static Future<IconGeometry> _read(String icon, double sampleStep) async {
    final resolve = _resolver;
    if (resolve != null) {
      final spec = await resolve(icon);
      if (spec != null) {
        return _build(
          SvgIcon.fromManifest(<String, Object?>{
            'vb': spec.viewBox,
            'fill': spec.isFill,
            'd': spec.pathData,
          }),
          sampleStep,
        );
      }
    }
    final asset = _manifestAsset;
    if (asset != null) {
      final reading = _manifest ??= _readManifest(asset);
      final Map<String, Object?> manifest;
      try {
        manifest = await reading;
      } on Object {
        if (identical(_manifest, reading)) _manifest = null;
        rethrow;
      }
      final entry = manifest[icon];
      if (entry != null) {
        if (entry is! Map<String, Object?>) {
          throw FormatException(
            'Not an icon manifest entry: "$icon" in $asset',
          );
        }
        return _build(SvgIcon.fromManifest(entry), sampleStep);
      }
    }
    // The geometry is what gets remembered. Letting the bundle keep the text as
    // well would hold every SVG in memory twice, and hold on to a failure.
    final svg = await bundle.loadString(icon, cache: false);
    return parse(svg, sampleStep: sampleStep);
  }

  static Future<Map<String, Object?>> _readManifest(String asset) async {
    final decoded = json.decode(await bundle.loadString(asset, cache: false));
    if (decoded is Map<String, Object?>) return decoded;
    throw FormatException('Not an icon manifest: $asset');
  }

  /// Parses SVG markup.
  ///
  /// [sampleStep] is how far apart [IconContour.points] may be. Nothing the
  /// package draws depends on it; it matters only to an effect of your own that
  /// moves those points.
  static IconGeometry parse(String svg, {double sampleStep = 0.6}) =>
      _build(SvgIcon.parse(svg), sampleStep);

  // ── building ──────────────────────────────────────────────────────────────

  /// [line] running the way a hand would draw it.
  ///
  /// That is the way its author did, but for ticks. A hand starts one with the
  /// short leg, and some of the best known icon sets with the long one.
  static Polybezier _asWritten(Polybezier line) {
    final n = line.segments;
    if (line.isClosed || n < 2 || n > 6) return line;
    final xy = line.xy;
    var low = 0;
    for (var k = 1; k <= n; k++) {
      if (xy[6 * k + 1] > xy[6 * low + 1]) low = k;
    }
    final corner = Offset(xy[6 * low], xy[6 * low + 1]);
    final first = Offset(xy[0], xy[1]) - corner;
    final last = Offset(xy[6 * n], xy[6 * n + 1]) - corner;
    final a = first.distance, b = last.distance;
    final isBackwards =
        // Down a long leg from the right, and up a short one to the left,
        first.dx > 0 &&
        last.dx < 0 &&
        b < 0.85 * a &&
        // both of them straight,
        a > 0.92 * line.lengths[low] &&
        b > 0.92 * (line.length - line.lengths[low]) &&
        // and more or less square to each other.
        (first.dx * last.dx + first.dy * last.dy).abs() < 0.5 * a * b;
    return isBackwards ? line.reversed() : line;
  }

  static IconGeometry _build(SvgIcon icon, double sampleStep) {
    final fit = grid / icon.viewBox;
    final onGrid = SvgTransform(fit, 0, 0, fit, 0, 0);

    // One that turns out to draw nothing has no say in how the rest is drawn.
    final drawn = <(SvgShape, List<IconContour>)>[];
    for (final shape in icon.shapes) {
      final m = shape.transform;
      final builder = PolybezierBuilder(
        transform: m == null ? onGrid : onGrid * m,
        keepDots: shape.stroke,
        closeAll: !shape.stroke,
        closeTouching: shape.cap == SvgCap.round && shape.join == SvgJoin.round,
      );
      parseSvgPathData(shape.data, builder);
      final contours = <IconContour>[
        for (final curve in builder.finish())
          contourAlong(
            shape.fill ? curve : _asWritten(curve),
            sampleStep: sampleStep,
          ),
      ];
      if (!contours.every((c) => _isSane(c.curve))) {
        throw FormatException('An icon cannot be infinitely large', shape.data);
      }
      if (contours.isNotEmpty) drawn.add((shape, contours));
    }

    // The pen most of the icon is drawn with is the icon's own; a shape drawn
    // with another keeps its difference as a ratio, so asking for a different
    // stroke width scales the whole drawing evenly.
    final strokes = <SvgShape>[
      for (final (shape, _) in drawn)
        if (shape.stroke) shape,
    ];
    final width = _mostCommon(
      strokes.map((s) => s.strokeWidth ?? 2 / fit),
      0.0,
    );
    final cap = _mostCommon(strokes.map((s) => s.cap), SvgCap.round);
    final join = _mostCommon(strokes.map((s) => s.join), SvgJoin.round);

    final shapes = <_Shape>[];
    final layers = <_Shape>[];
    for (final (shape, contours) in drawn) {
      final ink = Ink(
        fill: shape.fill,
        stroke: shape.stroke,
        evenOdd: shape.evenOdd,
        weight:
            shape.stroke && width > 0
                ? (shape.strokeWidth ?? 2 / fit) / width
                : 1,
        opacity: shape.opacity,
        cap: StrokeCap.values[shape.cap.index],
        join: StrokeJoin.values[shape.join.index],
      );
      shapes.add(_Shape(ink, contours));
      // Neighbouring strokes of one ink are one draw, which also keeps a
      // translucent icon from darkening where its lines cross. Fills stay
      // apart: winding rules of separate shapes must not meet.
      if (!shape.fill && layers.isNotEmpty && layers.last.ink == ink) {
        layers.last.contours.addAll(contours);
      } else {
        layers.add(_Shape(ink, List<IconContour>.of(contours)));
      }
    }
    final contours = <IconContour>[for (final s in shapes) ...s.contours];

    final isFill = shapes.isNotEmpty && strokes.isEmpty;
    final path = Path();
    if (isFill && shapes.every((s) => s.ink.evenOdd)) {
      path.fillType = PathFillType.evenOdd;
    }
    for (final c in contours) {
      c.curve.appendTo(path);
    }
    // One layer drawn with the icon's own pen is just [path].
    final plain =
        layers.length <= 1 &&
        layers.every(
          (l) =>
              l.ink.opacity == 1 &&
              l.ink.weight == 1 &&
              l.ink.fill != l.ink.stroke,
        );
    return IconGeometry._(
      path: path,
      contours: contours,
      shapes: shapes,
      isFill: isFill,
      strokeWidth: width > 0 ? width * fit : 2,
      strokeCap: StrokeCap.values[cap.index],
      strokeJoin: StrokeJoin.values[join.index],
      layers: plain ? null : layers,
    );
  }

  static T _mostCommon<T>(Iterable<T> values, T otherwise) {
    final counts = <T, int>{};
    for (final v in values) {
      counts[v] = (counts[v] ?? 0) + 1;
    }
    var best = otherwise;
    var most = 0;
    counts.forEach((value, n) {
      if (n > most) {
        most = n;
        best = value;
      }
    });
    return best;
  }

  /// Whether [curve] is of a size to do sums with.
  static bool _isSane(Polybezier curve) {
    const most = 1e9;
    return curve.length < most &&
        curve.xy[0].abs() < most &&
        curve.xy[1].abs() < most;
  }

  /// Splits one filled shape into the figures that can move on their own: each
  /// outer edge with the holes directly inside it, and whatever overlaps it. An
  /// island inside a hole is a figure again.
  static List<IconPiece> _figures(List<IconContour> contours, Ink ink) {
    final n = contours.length;
    if (n <= 1) {
      return <IconPiece>[
        for (final c in contours) _pieceOf([c], ink),
      ];
    }
    // No icon has as many, and telling them apart takes the square of it.
    if (n > 1000) return <IconPiece>[_pieceOf(contours, ink)];
    final figure = List<int>.generate(n, (i) => i);
    int root(int i) => figure[i] == i ? i : figure[i] = root(figure[i]);

    // The tightest contour wholly around each one, and how many times all of
    // those go round it. Outlines that cross are joined there and then: apart,
    // they would no longer paint what they paint together.
    final parent = List<int>.filled(n, -1);
    final winding = List<int>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        if (i == j) continue;
        final times = _windingOf(contours[j], contours[i]);
        if (times == 0) continue;
        if (times == null) {
          figure[root(i)] = root(j);
          continue;
        }
        winding[i] += times;
        if (parent[i] < 0 || _area(contours[j]) < _area(contours[parent[i]])) {
          parent[i] = j;
        }
      }
    }
    for (var i = 0; i < n; i++) {
      // With ink around it, it cuts a hole in that, or adds nothing.
      if (ink.evenOdd ? winding[i].isOdd : winding[i] != 0) {
        figure[root(i)] = root(parent[i]);
      }
    }
    final groups = <int, List<IconContour>>{};
    for (var i = 0; i < n; i++) {
      (groups[root(i)] ??= <IconContour>[]).add(contours[i]);
    }
    return <IconPiece>[
      for (final g in groups.values) _pieceOf(g, ink, shape: contours),
    ];
  }

  static IconPiece _pieceOf(
    List<IconContour> contours,
    Ink ink, {
    Object? shape,
  }) => pieceOf(
    contours,
    ink.stroke && contours.every((c) => c.isClosed) ? ink.forRing : ink,
    shape: shape,
  );

  static double _area(IconContour c) => c.bounds.width * c.bounds.height;

  /// How many times [outer] goes round [inner], going by a few points of it, or
  /// null if the two cross.
  static int? _windingOf(IconContour outer, IconContour inner) {
    if (!outer.bounds.overlaps(inner.bounds)) return 0;
    const probes = 8;
    final xy = inner.curve.roughSample(probes + 1);
    final times = outer.curve.windingAt(xy[0], xy[1]);
    for (var i = 1; i < probes; i++) {
      if (outer.curve.windingAt(xy[2 * i], xy[2 * i + 1]) != times) return null;
    }
    return times;
  }

  @override
  String toString() =>
      'IconGeometry(${pieces.length} pieces, '
      '${isFill ? 'fill' : 'stroke $strokeWidth'})';
}

/// Some of an icon's contours and the one ink they are drawn in.
final class _Shape {
  _Shape(this.ink, this.contours);

  final Ink ink;
  final List<IconContour> contours;

  late final Path _path = () {
    final path = Path()..fillType = ink.fillType;
    for (final c in contours) {
      c.curve.appendTo(path);
    }
    return path;
  }();

  void paint(Canvas canvas, Paint pen) => ink.paint(canvas, _path, pen);
}

/// Whether [icon] is SVG markup, rather than the name of something to load.
bool isMarkup(String icon) => icon.contains('<');

/// Says what went wrong with [icons], the way Flutter says it of an image.
void reportBrokenIcons(List<String> icons, Object error, StackTrace stack) {
  String name(String icon) {
    final line = icon.trim().replaceAll(RegExp(r'\s+'), ' ');
    return line.length > 80 ? '${line.substring(0, 80)}…' : line;
  }

  FlutterError.reportError(
    FlutterErrorDetails(
      exception: error,
      stack: stack,
      library: 'iconic_morph',
      context: ErrorDescription(
        'while loading ${icons.map((i) => '"${name(i)}"').join(' and ')}',
      ),
    ),
  );
}

/// The workings of an icon, for the rest of the package. Not exported.
extension GeometryInternals on IconGeometry {
  /// Paints the icon as [eye] sees it once it has turned by [angle].
  ///
  /// A line keeps its width however far it has turned. A silhouette gets a hair
  /// of thickness for that, or it would vanish side-on.
  void paintTurned(
    Canvas canvas,
    Projector3D eye,
    double angle,
    Paint pen, {
    double alpha = 1,
    bool Function(int index)? skip,
  }) {
    final away = 1 - math.cos(angle).abs();
    paintThrough(
      canvas,
      eye.viewAt(angle, viewBox / 2),
      pen,
      alpha: alpha,
      edge: 0.4 * pen.strokeWidth * away * away,
      skip: skip,
    );
  }

  /// Paints the icon as seen through [view], its lines at constant width.
  ///
  /// [edge] gives a silhouette that thickness, for one that is seen side-on.
  /// [skip] leaves a piece out for the caller to draw some other way.
  void paintThrough(
    Canvas canvas,
    PlaneView view,
    Paint pen, {
    double alpha = 1,
    double edge = 0,
    bool Function(int index)? skip,
  }) {
    if (_layers != null || isFill) {
      void paintPieces(double alpha) => drawTogether(canvas, pen, () {
        for (var i = 0; i < pieces.length; i++) {
          if (skip != null && skip(i)) continue;
          pieces[i].paintThrough(canvas, view, pen, alpha: alpha, edge: edge);
        }
      });

      if (alpha <= 0) return;
      if (alpha >= 1 || !fadesAsOne) return paintPieces(alpha);
      final color = pen.color;
      drawAsOne(canvas, viewBox, color.withValues(alpha: color.a * alpha), (
        solid,
      ) {
        pen.color = solid;
        paintPieces(1);
      });
      pen.color = color;
      return;
    }
    // Lines of a single ink go down in one draw.
    drawLine(canvas, pen, (path) {
      for (var i = 0; i < contours.length; i++) {
        if (skip != null && skip(i)) continue;
        contours[i].curve.appendProjected(path, view);
      }
    }, alpha: alpha);
  }

  /// Paints the settled icon without the pieces [skip] names, for the caller to
  /// draw some other way.
  void paintWithout(
    Canvas canvas,
    Paint pen,
    bool Function(IconPiece piece) skip,
  ) => drawTogether(canvas, pen, () {
    for (final piece in pieces) {
      if (!skip(piece)) piece.paint(canvas, pen);
    }
  });

  /// Paints the settled icon with its line heavier by [swell], a share of the
  /// pen's width. A silhouette swells by as much around its edge.
  void paintSwollen(Canvas canvas, Paint pen, double swell) {
    final width = pen.strokeWidth;
    pen.strokeWidth = width * (1 + swell);
    paint(canvas, pen);
    pen.strokeWidth = width;
    for (final piece in pieces) {
      if (!piece.isFill) continue;
      drawInk(
        canvas,
        piece.path,
        pen,
        style: PaintingStyle.stroke,
        alpha: piece.opacity,
        width: width * swell,
        join: StrokeJoin.round,
      );
    }
  }

  /// Whether translucent ink would show one part of the icon through another, so
  /// that it had better be drawn as one; see [drawAsOne].
  bool get showsThrough => _showsThrough;

  /// Whether that goes for an effect on it too, which may run a line along the
  /// edge of a solid.
  bool get fadesAsOne => _fadesAsOne;

  /// Whether every piece is a line of the icon's own single ink, so that any
  /// number of them can share one draw call.
  bool get isPlainLines => _layers == null && !isFill;

  /// Whether that goes for stretches of them too, whose ends show.
  bool get isPlainStretches => isPlainLines && _endsAlike;
}
