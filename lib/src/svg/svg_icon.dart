// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

/// Reads an SVG document down to what it draws: a list of inked shapes on a
/// square box. Pure Dart, no `dart:ui`, so the `iconic_morph:bake` CLI and the
/// runtime share it and a baked manifest can never drift from a live parse.
library;

import 'dart:math' as math;

import 'svg_path.dart';

/// How the end of a stroked line is drawn. Same order as `dart:ui`'s
/// `StrokeCap`, so an index converts one into the other.
enum SvgCap { butt, round, square }

/// How two stroked segments meet. Same order as `dart:ui`'s `StrokeJoin`.
enum SvgJoin { miter, round, bevel }

/// A 2×3 affine transform: `x' = a·x + c·y + e`, `y' = b·x + d·y + f`, the
/// order SVG's own `matrix(a b c d e f)` uses.
final class SvgTransform {
  const SvgTransform(this.a, this.b, this.c, this.d, this.e, this.f);

  static const SvgTransform identity = SvgTransform(1, 0, 0, 1, 0, 0);

  final double a, b, c, d, e, f;

  bool get isIdentity =>
      a == 1 && b == 0 && c == 0 && d == 1 && e == 0 && f == 0;

  /// How much this scales a length, averaged over directions. What a stroke
  /// width is multiplied by.
  double get scale => math.sqrt((a * d - b * c).abs());

  /// This transform applied after [inner], as in nested SVG groups.
  SvgTransform operator *(SvgTransform inner) => SvgTransform(
    a * inner.a + c * inner.b,
    b * inner.a + d * inner.b,
    a * inner.c + c * inner.d,
    b * inner.c + d * inner.d,
    a * inner.e + c * inner.f + e,
    b * inner.e + d * inner.f + f,
  );

  /// Parses a `transform` attribute. An unreadable function ends the list, and
  /// whatever came before it still applies.
  static SvgTransform parse(String source) {
    var out = identity;
    for (final match in _function.allMatches(source)) {
      final v = _numbers(match.group(2)!);
      double at(int i, [double otherwise = 0]) =>
          i < v.length ? v[i] : otherwise;
      if (v.isEmpty) return out;
      switch (match.group(1)) {
        case 'matrix' when v.length >= 6:
          out *= SvgTransform(v[0], v[1], v[2], v[3], v[4], v[5]);
        case 'translate':
          out *= SvgTransform(1, 0, 0, 1, v[0], at(1));
        case 'scale':
          out *= SvgTransform(v[0], 0, 0, at(1, v[0]), 0, 0);
        case 'rotate':
          final r = v[0] * math.pi / 180;
          final cos = math.cos(r), sin = math.sin(r);
          final x = at(1), y = at(2);
          out *= SvgTransform(
            cos,
            sin,
            -sin,
            cos,
            x - cos * x + sin * y,
            y - sin * x - cos * y,
          );
        case 'skewX':
          out *= SvgTransform(1, 0, math.tan(v[0] * math.pi / 180), 1, 0, 0);
        case 'skewY':
          out *= SvgTransform(1, math.tan(v[0] * math.pi / 180), 0, 1, 0, 0);
        default:
          return out;
      }
    }
    return out;
  }

  static final RegExp _function = RegExp(r'\b([a-zA-Z]+)\s*\(([^()]*)\)');
}

/// One shape of an icon: its outline as path data, and how it is inked.
///
/// A shape may fill, stroke, or do both. Shapes that do neither never leave the
/// reader.
final class SvgShape {
  const SvgShape(
    this.data, {
    this.transform,
    this.fill = false,
    this.stroke = true,
    this.evenOdd = false,
    this.strokeWidth,
    this.cap = SvgCap.round,
    this.join = SvgJoin.round,
    this.opacity = 1,
  });

  /// SVG path data in the shape's own coordinates.
  final String data;

  /// Takes [data] onto the icon's box; null when it is already there.
  final SvgTransform? transform;

  final bool fill;
  final bool stroke;

  /// Whether the interior is decided by the even-odd rule rather than winding.
  final bool evenOdd;

  /// Authored stroke width on the icon's box; null when the source named none.
  final double? strokeWidth;

  final SvgCap cap;
  final SvgJoin join;

  /// Authored opacity, 0..1: the light half of a duotone icon.
  final double opacity;
}

/// An SVG document reduced to its drawing: [shapes] in paint order on a
/// 0-origin square box [viewBox] units wide.
///
/// Every visible primitive (`path`, `rect`, `circle`, `ellipse`, `line`,
/// `polyline`, `polygon`) becomes path data. Groups, transforms, presentation
/// attributes, inline styles, simple `<style>` rules and `<use>` references are
/// resolved. Invisible geometry, such as the empty 24×24 square many icon sets
/// ship as a bounding box, is dropped.
final class SvgIcon {
  const SvgIcon({required this.viewBox, required this.shapes});

  /// Edge of the square box. An offset or oblong source `viewBox` is moved to
  /// the origin and centred in a square of its longer side, which is how a
  /// browser fits it.
  final double viewBox;

  final List<SvgShape> shapes;

  /// Whether the icon is a silhouette throughout, with no stroked line in it.
  bool get isFill =>
      shapes.isNotEmpty && shapes.every((s) => s.fill && !s.stroke);

  /// Reads an SVG document, or a fragment of one.
  factory SvgIcon.parse(String svg) => _DocumentReader(svg).read();

  /// Reads a manifest entry written by [toManifest], or by any earlier release:
  /// those carry only `vb`, `fill` and a list of plain path strings.
  factory SvgIcon.fromManifest(Map<String, Object?> entry) {
    final fill = entry['fill'] == true;
    final width = (entry['sw'] as num?)?.toDouble();
    SvgShape shape(Object? value) {
      final map = value is Map ? value : const <Object?, Object?>{};
      final data = value is String ? value : map['d'];
      if (data is! String) {
        throw FormatException('Expected path data in an icon manifest', value);
      }
      final m = map['m'] as List?;
      double n(int i) => (m![i] as num).toDouble();
      final fills = map['fill'] as bool? ?? fill;
      final strokes = map['stroke'] as bool? ?? !fills;
      return SvgShape(
        data,
        transform:
            m == null ? null : SvgTransform(n(0), n(1), n(2), n(3), n(4), n(5)),
        fill: fills,
        stroke: strokes,
        evenOdd: map['eo'] == true,
        strokeWidth:
            !strokes
                ? null
                : map.containsKey('sw')
                ? (map['sw'] as num?)?.toDouble()
                : width,
        cap: _named(SvgCap.values, map['cap']) ?? SvgCap.round,
        join: _named(SvgJoin.values, map['join']) ?? SvgJoin.round,
        opacity: (map['o'] as num?)?.toDouble() ?? 1,
      );
    }

    final box = (entry['vb'] as num?)?.toDouble() ?? 24;
    if (!box.isFinite || box <= 0) {
      throw FormatException('An icon needs a box with some size to it', box);
    }
    return SvgIcon(
      viewBox: box,
      shapes: <SvgShape>[for (final d in entry['d']! as List) shape(d)],
    );
  }

  /// The JSON-ready form `dart run iconic_morph:bake` writes. A shape inked the
  /// way the whole icon is stays a bare path string; only what differs is
  /// spelled out.
  Map<String, Object?> toManifest() {
    final fill = isFill;
    double? width;
    for (final s in shapes) {
      if (s.stroke && s.strokeWidth != null) {
        width = s.strokeWidth;
        break;
      }
    }
    return <String, Object?>{
      'vb': _tidy(viewBox),
      'fill': fill,
      if (width != null) 'sw': _tidy(width),
      'd': <Object?>[for (final s in shapes) _shapeToJson(s, fill, width)],
    };
  }

  static Object _shapeToJson(SvgShape s, bool iconFill, double? iconWidth) {
    final m = s.transform;
    final extra = <String, Object?>{
      if (m != null)
        'm': <num>[
          for (final v in [m.a, m.b, m.c, m.d, m.e, m.f]) _tidy(v),
        ],
      if (s.fill != iconFill) 'fill': s.fill,
      if (s.stroke == s.fill) 'stroke': s.stroke,
      if (s.evenOdd) 'eo': true,
      if (s.stroke && s.strokeWidth != iconWidth)
        'sw': s.strokeWidth == null ? null : _tidy(s.strokeWidth!),
      if (s.stroke && s.cap != SvgCap.round) 'cap': s.cap.name,
      if (s.stroke && s.join != SvgJoin.round) 'join': s.join.name,
      if (s.opacity != 1) 'o': _tidy(s.opacity),
    };
    return extra.isEmpty ? s.data : <String, Object?>{'d': s.data, ...extra};
  }

  /// Whole numbers print as integers, so a manifest reads `24`, not `24.0`.
  static num _tidy(double v) =>
      v == v.roundToDouble() && v.abs() < 1e15 ? v.toInt() : v;

  static T? _named<T extends Enum>(List<T> values, Object? name) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return null;
  }
}

/// Every number in [source], whatever separates them.
List<double> _numbers(String source) => <double>[
  for (final m in _number.allMatches(source)) double.parse(m.group(0)!),
];

final RegExp _number = RegExp(r'[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?');

// ── markup ──────────────────────────────────────────────────────────────────

/// An element of the document: just enough of a DOM to resolve inheritance,
/// styles and references.
final class _Node {
  _Node(this.name, this.attributes, this.size);

  /// Lower-cased, without a namespace prefix.
  final String name;
  final Map<String, String> attributes;

  /// How long the tag is.
  final int size;
  final List<_Node> children = <_Node>[];

  /// Raw content, kept for `<style>` only.
  String text = '';
}

/// How deep elements may nest, by way of a `<use>` or not, and how much there may
/// be to read in all, in characters or thereabouts, with every use of an element
/// counting as another. No icon comes near either. A file made to bring an app down
/// does.
const int _deepest = 200;
const int _most = 10000000;

/// Scans markup into a tree. Lenient by design: an unclosed tag, a stray close
/// or a missing root still yields whatever could be read.
_Node _parseMarkup(String s) {
  final root = _Node('', const <String, String>{}, 0);
  final open = <_Node>[root];
  late final lower = s.toLowerCase();
  final n = s.length;
  var i = 0;

  bool isSpace(int unit) => unit == 0x20 || (unit >= 0x09 && unit <= 0x0D);
  int find(String token, int from) => from >= n ? -1 : s.indexOf(token, from);
  int after(String token, int from) {
    final at = find(token, from);
    return at < 0 ? n : at + token.length;
  }

  while (true) {
    final tag = find('<', i);
    if (tag < 0 || tag + 1 >= n) return root;

    final next = s.codeUnitAt(tag + 1);
    if (next == 0x21 /* ! */ ) {
      if (s.startsWith('<!--', tag)) {
        i = after('-->', tag + 4);
      } else if (s.startsWith('<![CDATA[', tag)) {
        i = after(']]>', tag + 9);
      } else {
        // A doctype may carry an internal subset in brackets, with its own '>'.
        i = after('>', tag);
        final subset = s.substring(tag, i).indexOf('[');
        if (subset >= 0) i = after('>', after(']', tag + subset));
      }
      continue;
    }
    if (next == 0x3F /* ? */ ) {
      i = after('?>', tag);
      continue;
    }

    // The name, up to whitespace, a slash or the end of the tag.
    final closing = next == 0x2F /* / */;
    var j = closing ? tag + 2 : tag + 1;
    final nameStart = j;
    while (j < n) {
      final unit = s.codeUnitAt(j);
      if (isSpace(unit) || unit == 0x2F || unit == 0x3E) break;
      j++;
    }
    var name = s.substring(nameStart, j).toLowerCase();
    final colon = name.indexOf(':');
    if (colon >= 0) name = name.substring(colon + 1);

    if (closing) {
      for (var k = open.length - 1; k > 0; k--) {
        if (open[k].name == name) {
          open.length = k;
          break;
        }
      }
      i = after('>', j);
      continue;
    }

    final attributes = <String, String>{};
    var selfClosing = false;
    while (j < n) {
      final unit = s.codeUnitAt(j);
      if (unit == 0x3E /* > */ ) {
        j++;
        break;
      }
      if (unit == 0x2F /* / */ ) {
        selfClosing = true;
        j++;
        continue;
      }
      if (isSpace(unit)) {
        j++;
        continue;
      }
      selfClosing = false;

      final keyStart = j;
      while (j < n) {
        final u = s.codeUnitAt(j);
        if (u == 0x3D || u == 0x3E || u == 0x2F || isSpace(u)) break;
        j++;
      }
      final key = s.substring(keyStart, j);
      while (j < n && isSpace(s.codeUnitAt(j))) {
        j++;
      }
      if (j >= n || s.codeUnitAt(j) != 0x3D /* = */ ) {
        if (j == keyStart) j++; // a stray '=' with no name: step over it
        continue;
      }
      j++;
      while (j < n && isSpace(s.codeUnitAt(j))) {
        j++;
      }
      if (j >= n) break;
      final quote = s.codeUnitAt(j);
      final int valueStart, valueEnd;
      if (quote == 0x22 || quote == 0x27) {
        valueStart = j + 1;
        final end = find(quote == 0x22 ? '"' : "'", valueStart);
        valueEnd = end < 0 ? n : end;
        j = valueEnd + 1;
      } else {
        // Unquoted, as HTML minifiers leave it: runs to a space or the tag end.
        valueStart = j;
        while (j < n) {
          final u = s.codeUnitAt(j);
          if (isSpace(u) || u == 0x3E || s.startsWith('/>', j)) break;
          j++;
        }
        valueEnd = j;
      }
      final value = s.substring(valueStart, valueEnd);
      attributes[key == 'xlink:href' ? 'href' : key] =
          value.contains('&') ? _unescape(value) : value;
    }
    i = j;

    final node = _Node(name, attributes, j - tag);
    open.last.children.add(node);
    if (selfClosing) continue;
    if (name == 'style' || name == 'script') {
      i = math.min(i, n);
      final end = lower.indexOf('</$name', i);
      node.text = s.substring(i, end < 0 ? n : end);
      i = end < 0 ? n : after('>', end);
    } else if (open.length > _deepest) {
      throw FormatException('More than $_deepest elements deep', s, tag);
    } else {
      open.add(node);
    }
  }
}

String _unescape(String value) =>
    value.replaceAllMapped(RegExp('&(#x?)?([0-9a-zA-Z]+);'), (m) {
      final body = m.group(2)!;
      if (m.group(1) case final numeric?) {
        final code = int.tryParse(body, radix: numeric == '#x' ? 16 : 10);
        return code == null || code > 0x10FFFF
            ? m.group(0)!
            : String.fromCharCode(code);
      }
      return const {
            'quot': '"',
            'apos': "'",
            'lt': '<',
            'gt': '>',
            'amp': '&',
          }[body] ??
          m.group(0)!;
    });

// ── styles ──────────────────────────────────────────────────────────────────

/// One `<style>` rule with a simple selector: a type, classes, an id, or a
/// compound of them (`path.a`). That is all icon exporters write; a rule with
/// anything fancier is skipped rather than misapplied.
final class _Rule {
  _Rule(this.type, this.id, this.classes, this.declarations);

  final String? type;
  final String? id;
  final List<String> classes;
  final Map<String, String> declarations;

  int get specificity =>
      (id == null ? 0 : 100) + classes.length * 10 + (type == null ? 0 : 1);

  bool matches(_Node node, Set<String> nodeClasses) =>
      (type == null || type == node.name) &&
      (id == null || id == node.attributes['id']) &&
      classes.every(nodeClasses.contains);
}

Map<String, String> _declarations(String source) {
  final out = <String, String>{};
  for (final part in source.split(';')) {
    final colon = part.indexOf(':');
    if (colon <= 0) continue;
    var value = part.substring(colon + 1).trim();
    if (value.endsWith('!important')) {
      value = value.substring(0, value.length - 10).trimRight();
    }
    out[part.substring(0, colon).trim().toLowerCase()] = value;
  }
  return out;
}

String _withoutComments(String css) {
  final out = StringBuffer();
  var i = 0;
  while (true) {
    final start = css.indexOf('/*', i);
    final end = start < 0 ? -1 : css.indexOf('*/', start + 2);
    if (end < 0) return (out..write(css.substring(i))).toString();
    out.write(css.substring(i, start));
    i = end + 2;
  }
}

List<_Rule> _parseRules(String css) {
  final source = _withoutComments(
    css,
  ).replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '');
  final rules = <_Rule>[];
  var i = 0;
  while (true) {
    final brace = source.indexOf('{', i);
    if (brace < 0) break;
    // An @import or @charset has no block, and ends at its semicolon.
    final prelude = source.substring(i, brace).split(';').last.trim();
    if (prelude.startsWith('@')) {
      // An at-rule may nest blocks; step over the whole of it.
      var depth = 1, j = brace + 1;
      while (j < source.length && depth > 0) {
        final unit = source[j++];
        if (unit == '{') depth++;
        if (unit == '}') depth--;
      }
      i = j;
      continue;
    }
    final close = source.indexOf('}', brace);
    final body = source.substring(brace + 1, close < 0 ? null : close);
    final declarations = _declarations(body);
    for (final selector in prelude.split(',')) {
      final m = _selector.firstMatch(selector.trim());
      if (m == null) continue;
      final type = m.group(1);
      String? id;
      final classes = <String>[];
      for (final p in _selectorPart.allMatches(m.group(2)!)) {
        final text = p.group(0)!;
        text.startsWith('#')
            ? id = text.substring(1)
            : classes.add(text.substring(1));
      }
      if (type == null && id == null && classes.isEmpty) continue;
      rules.add(
        _Rule(
          type == '*' ? null : type?.toLowerCase(),
          id,
          classes,
          declarations,
        ),
      );
    }
    if (close < 0) break;
    i = close + 1;
  }
  // Later rules win ties, so the sort has to keep source order within a
  // specificity; Dart's list sort does not promise that.
  final order = List<int>.generate(rules.length, (k) => k)..sort((a, b) {
    final d = rules[a].specificity.compareTo(rules[b].specificity);
    return d != 0 ? d : a.compareTo(b);
  });
  return <_Rule>[for (final k in order) rules[k]];
}

final RegExp _selector = RegExp(r'^([a-zA-Z][\w-]*|\*)?((?:[.#][\w-]+)*)$');
final RegExp _selectorPart = RegExp(r'[.#][\w-]+');

// ── drawing ─────────────────────────────────────────────────────────────────

/// The inherited half of an element's style.
final class _Paint {
  const _Paint({
    this.fill,
    this.stroke,
    this.width,
    this.cap,
    this.join,
    this.evenOdd = false,
    this.visible = true,
    this.classed = false,
    this.fillOpacity = 1,
    this.strokeOpacity = 1,
  });

  /// Null means no ancestor ever said. SVG calls that black for a fill and
  /// nothing for a stroke; [_DocumentReader] decides what it means for an icon.
  final String? fill;
  final String? stroke;

  /// The pen, as far as it was described.
  final double? width;
  final SvgCap? cap;
  final SvgJoin? join;
  final bool evenOdd;
  final bool visible;

  /// Whether a class was given, which a style sheet elsewhere may know about.
  final bool classed;
  final double fillOpacity;
  final double strokeOpacity;

  /// Whether anything at all suggests a line drawing whose stroke is said
  /// somewhere else.
  bool get hintsAtStroke =>
      classed || width != null || cap != null || join != null;
}

/// Notices whether any subpath encloses something, and so has an inside to fill.
final class _AreaProbe extends SvgPathSink {
  _AreaProbe({required this.tolerance, required this.gap, required this.open});

  /// How near its start a line must come to count as back.
  final double tolerance;

  /// The share of its length by which it may stop short of there and still do so.
  final double gap;

  /// Whether a line that never comes back counts as well, if it goes round
  /// something on the way. A fill closes that too.
  final bool open;

  bool encloses = false;
  bool _returns = false;
  double _startX = 0, _startY = 0;
  double _x = 0, _y = 0;
  double _length = 0, _area = 0;

  /// Judges the subpath that has just ended.
  void end() {
    final dx = _x - _startX, dy = _y - _startY;
    final returns = _returns || math.sqrt(dx * dx + dy * dy) < _length * gap;
    // As a share of its length squared, a disc covers a twelfth, and a tick or a
    // triangle a little more or less than that. A stroke that is only somewhat
    // bent is not a shape.
    final share = returns ? 1e-4 : (open ? 0.04 : double.infinity);
    if (_area > share * _length * _length) encloses = true;
    _returns = false;
    _length = _area = 0;
  }

  @override
  void moveTo(double x, double y) {
    end();
    _startX = _x = x;
    _startY = _y = y;
  }

  @override
  void lineTo(double x, double y) {
    final dx = x - _x, dy = y - _y;
    _length += math.sqrt(dx * dx + dy * dy);
    // What the way there sweeps over, as seen from the start. Whichever way
    // round that is, it is part of what is covered.
    _area += ((_x - _startX) * dy - (_y - _startY) * dx).abs() / 2;
    _x = x;
    _y = y;
    _returns =
        (x - _startX).abs() <= tolerance && (y - _startY).abs() <= tolerance;
  }

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    final x0 = _x, y0 = _y;
    const cuts = 8;
    for (var j = 1; j <= cuts; j++) {
      final t = j / cuts, u = 1 - t;
      final a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t;
      final d = t * t * t;
      lineTo(
        a * x0 + b * x1 + c * x2 + d * x3,
        a * y0 + b * y1 + c * y2 + d * y3,
      );
    }
  }

  @override
  void close() {
    _returns = true;
    end();
    _x = _startX;
    _y = _startY;
  }
}

/// Notices whether an outline is one upright rectangle and nothing else.
final class _RectangleProbe extends SvgPathSink {
  _RectangleProbe(this._transform);

  final SvgTransform? _transform;
  double _left = double.infinity, _top = double.infinity;
  double _right = double.negativeInfinity, _bottom = double.negativeInfinity;
  double _startX = 0, _startY = 0;
  double _x = 0, _y = 0;
  int _starts = 0, _edges = 0;
  bool _isUpright = true;

  void _goTo(double x, double y) {
    const hair = 1e-6;
    final across = (x - _x).abs() > hair, down = (y - _y).abs() > hair;
    if (across && down) _isUpright = false;
    if (across || down) _edges++;
    _x = x;
    _y = y;
    _left = math.min(_left, x);
    _top = math.min(_top, y);
    _right = math.max(_right, x);
    _bottom = math.max(_bottom, y);
  }

  @override
  void moveTo(double x, double y) {
    _starts++;
    final m = _transform;
    _x = _startX = m == null ? x : m.a * x + m.c * y + m.e;
    _y = _startY = m == null ? y : m.b * x + m.d * y + m.f;
  }

  @override
  void lineTo(double x, double y) {
    final m = _transform;
    m == null
        ? _goTo(x, y)
        : _goTo(m.a * x + m.c * y + m.e, m.b * x + m.d * y + m.f);
  }

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => _isUpright = false;

  @override
  void close() => _goTo(_startX, _startY);

  /// Whether it is one that covers the box at ([x], [y]), give or take [give].
  bool covers(
    double x,
    double y,
    double width,
    double height, {
    required double give,
  }) {
    close(); // as a fill does
    return _isUpright &&
        _starts == 1 &&
        _edges == 4 &&
        _left <= x + give &&
        _top <= y + give &&
        _right >= x + width - give &&
        _bottom >= y + height - give;
  }
}

final class _DocumentReader {
  _DocumentReader(this._source);

  final String _source;
  final List<SvgShape> _shapes = <SvgShape>[];

  /// Outlines with `fill="none"` and never a word about a stroke. Strictly they
  /// draw nothing; see [_settle].
  final List<SvgShape> _unstroked = <SvgShape>[];

  /// Shapes with no paint named on them or any ancestor, as line drawings. They
  /// are in [_shapes] too, as the black fills SVG makes of them.
  final List<SvgShape> _undeclared = <SvgShape>[];

  /// Whether any of those looks like a line drawing in some other way.
  bool _hintsAtStroke = false;

  /// The colour the first shape is filled with, if that is all there is to it, and
  /// those of all the others.
  String? _groundColour;
  final Set<String> _colours = <String>{};

  /// The elements around the one being drawn, by way of a `<use>` or not, and how
  /// much has been read for those so far.
  final List<_Node> _open = <_Node>[];
  int _spent = 0;

  List<_Rule> _rules = const <_Rule>[];
  Map<String, _Node>? _byId;
  late final _Node _document;
  _Node? _root;

  double _boxWidth = 24;
  double _boxHeight = 24;

  /// Below this a shape is a design tool's invisible hit target, not ink.
  static const double _invisible = 0.02;

  SvgIcon read() {
    _document = _parseMarkup(_source);
    final css = StringBuffer();
    _collectCss(_document, css);
    if (css.isNotEmpty) _rules = _parseRules(css.toString());

    final svg =
        _root = _document.children.where((c) => c.name == 'svg').firstOrNull;
    final box = _numbers(svg?.attributes['viewBox'] ?? '');
    var x = 0.0, y = 0.0;
    if (box.length >= 4 && box[2] > 0 && box[3] > 0) {
      x = box[0];
      y = box[1];
      _boxWidth = box[2];
      _boxHeight = box[3];
    } else {
      final width = _length(svg?.attributes['width'], 0);
      final height = _length(svg?.attributes['height'], 0);
      if (width > 0 || height > 0) {
        _boxWidth = width > 0 ? width : height;
        _boxHeight = height > 0 ? height : width;
      }
    }

    final edge = math.max(_boxWidth, _boxHeight);
    final place = SvgTransform(
      1,
      0,
      0,
      1,
      (edge - _boxWidth) / 2 - x,
      (edge - _boxHeight) / 2 - y,
    );
    _visit(svg ?? _document, const _Paint(), place, 1);
    _settle();
    if (_hasBackdrop(edge)) _shapes.removeAt(0);
    return SvgIcon(viewBox: edge, shapes: _shapes);
  }

  /// Whether the first shape is what the icon lies on, rather than part of it: a
  /// rectangle over the whole of a box with an edge of [edge], with something of
  /// another colour on it. Drawing tools write one for the white of the artboard,
  /// and in a single colour it would hide everything there is.
  bool _hasBackdrop(double edge) {
    if (_groundColour == null ||
        _shapes.length < 2 ||
        _shapes.first.opacity < 1 ||
        _colours.every((colour) => colour == _groundColour)) {
      return false;
    }
    final ground = _shapes.first;
    final rectangle = _RectangleProbe(ground.transform);
    try {
      parseSvgPathData(ground.data, rectangle);
    } on FormatException {
      return false; // drawing it reports the error
    }
    return rectangle.covers(
      (edge - _boxWidth) / 2,
      (edge - _boxHeight) / 2,
      _boxWidth,
      _boxHeight,
      give: edge / 100,
    );
  }

  /// Decides the two cases where the document leaves its ink unsaid.
  void _settle() {
    // Nothing would draw, yet there are outlines waiting for a stroke that was
    // meant to come from a page's CSS. An icon that shows is the better answer.
    if (_shapes.isEmpty) _shapes.addAll(_unstroked);

    // An unpainted shape is a black fill in SVG, and an icon that paints its
    // other shapes meant exactly that. When nothing in the document names a
    // paint it may equally be a line drawing written by hand, so look: outlines
    // that come back to their start enclose something, open lines do not.
    if (_undeclared.isEmpty || _undeclared.length != _shapes.length) return;
    final probe = _AreaProbe(
      tolerance: math.max(_boxWidth, _boxHeight) / 100,
      // Many a logo leaves the last short edge to be closed by the fill. With
      // nothing about it to suggest a line, that is what it is.
      gap: _hintsAtStroke ? 0 : 0.15,
      // A file made to be opened anywhere is as solid as it shows there.
      open:
          !_hintsAtStroke && (_root?.attributes.containsKey('xmlns') ?? false),
    );
    for (final shape in _shapes) {
      try {
        parseSvgPathData(shape.data, probe);
      } on FormatException {
        // Whatever was readable has been probed; drawing it reports the error.
      }
      probe.end();
    }
    if (probe.encloses) return;
    _shapes
      ..clear()
      ..addAll(_undeclared);
  }

  void _collectCss(_Node node, StringBuffer out) {
    for (final child in node.children) {
      if (child.name == 'style') out.write(child.text);
      _collectCss(child, out);
    }
  }

  void _visit(
    _Node node,
    _Paint inherited,
    SvgTransform transform,
    double opacity, {
    _Node? use,
  }) {
    // A symbol is only there to be used.
    if (_hidden.contains(node.name) && (use == null || node.name != 'symbol')) {
      return;
    }
    _spent += 100 + node.size + 10 * _rules.length;
    if (_spent > _most) {
      throw const FormatException('There is too much in it for an icon');
    }
    if (_open.length > _deepest) {
      throw const FormatException('More than $_deepest elements deep');
    }
    final attributes = node.attributes;

    // Precedence, low to high: attribute, stylesheet, inline style.
    var css = const <String, String>{};
    if (_rules.isNotEmpty) {
      final classes = (attributes['class'] ?? '').split(RegExp(r'\s+')).toSet();
      css = <String, String>{
        for (final rule in _rules)
          if (rule.matches(node, classes)) ...rule.declarations,
      };
    }
    final inline = attributes['style'];
    if (inline != null) css = {...css, ..._declarations(inline)};
    String? look(String property) {
      final value = css[property] ?? attributes[property];
      return value == null || value == 'inherit' ? null : value.trim();
    }

    // It goes for everything inside as well, and is looked at anew for each.
    String? colour(String property) {
      final value = look(property);
      return value == null || value.length < 200
          ? value
          : value.substring(0, 200);
    }

    if (look('display') == 'none') return;
    final alpha = opacity * _fraction(look('opacity'), 1);
    if (alpha < _invisible) return;

    final width = look('stroke-width');
    final visibility = look('visibility');
    final rule = look('fill-rule');
    final paint = _Paint(
      fill: colour('fill') ?? inherited.fill,
      stroke: colour('stroke') ?? inherited.stroke,
      width:
          width == null
              ? inherited.width
              : _length(width, inherited.width ?? 1),
      cap:
          SvgIcon._named(SvgCap.values, look('stroke-linecap')) ??
          inherited.cap,
      join:
          SvgIcon._named(SvgJoin.values, look('stroke-linejoin')) ??
          inherited.join,
      evenOdd: rule == null ? inherited.evenOdd : rule == 'evenodd',
      visible: visibility == null ? inherited.visible : visibility == 'visible',
      classed: inherited.classed || attributes.containsKey('class'),
      fillOpacity: _fraction(look('fill-opacity'), inherited.fillOpacity),
      strokeOpacity: _fraction(look('stroke-opacity'), inherited.strokeOpacity),
    );

    final own = attributes['transform'];
    if (own != null) transform *= SvgTransform.parse(own);

    if (node.name == 'use') {
      final target = _lookUp(attributes['href']);
      // Something that uses itself has no end, and is not drawn at all.
      if (target == null || target == node || _open.contains(target)) return;
      transform *= SvgTransform(
        1,
        0,
        0,
        1,
        _length(attributes['x'], 0, _boxWidth),
        _length(attributes['y'], 0, _boxHeight),
      );
      _open.add(node);
      _visit(target, paint, transform, alpha, use: node);
      _open.removeLast();
      return;
    }
    if (node.name == 'symbol' || (node.name == 'svg' && node != _root)) {
      transform *= _fit(node, use);
    }

    if (paint.visible) {
      final data = _outline(node.name, attributes);
      if (data != null) _add(data, paint, transform, alpha);
    }
    _open.add(node);
    for (final child in node.children) {
      _visit(child, paint, transform, alpha);
    }
    _open.removeLast();
  }

  /// Fits the box of a `<symbol>` or a nested `<svg>` into the place it is given,
  /// by itself or by the element that uses it.
  SvgTransform _fit(_Node node, _Node? use) {
    double? length(String key, double whole) {
      final value = use?.attributes[key] ?? node.attributes[key];
      return value == null ? null : _length(value, whole, whole);
    }

    final own = node.attributes;
    final x = use == null ? _length(own['x'], 0, _boxWidth) : 0.0;
    final y = use == null ? _length(own['y'], 0, _boxHeight) : 0.0;
    final box = _numbers(own['viewBox'] ?? '');
    if (box.length < 4 || box[2] <= 0 || box[3] <= 0) {
      return SvgTransform(1, 0, 0, 1, x, y);
    }
    final width = length('width', _boxWidth) ?? _boxWidth;
    final height = length('height', _boxHeight) ?? _boxHeight;
    final k = math.min(width / box[2], height / box[3]);
    return SvgTransform(
      k,
      0,
      0,
      k,
      x + (width - box[2] * k) / 2 - box[0] * k,
      y + (height - box[3] * k) / 2 - box[1] * k,
    );
  }

  void _add(String data, _Paint paint, SvgTransform transform, double alpha) {
    final undeclared = paint.fill == null && paint.stroke == null;
    final strokeAlpha =
        alpha * paint.strokeOpacity * _alphaOf(paint.stroke ?? 'none');
    final strokes = paint.width != 0 && strokeAlpha >= _invisible;
    // A shape is black unless told otherwise. But one that names a stroke and
    // says nothing of a fill is a line drawing that forgot `fill="none"`: nobody
    // writes that by hand expecting a black blob behind the line.
    final fillAlpha =
        alpha *
        paint.fillOpacity *
        _alphaOf(paint.fill ?? (_alphaOf(paint.stroke) > 0 ? 'none' : 'black'));
    final fills = fillAlpha >= _invisible;
    // A line drawing whose stroke was left to a page's CSS, or never written
    // down. Whatever is said about the pen holds; the rest is house style.
    final drawing = SvgShape(
      data,
      transform: transform.isIdentity ? null : transform,
      strokeWidth: paint.width == null ? null : paint.width! * transform.scale,
      cap: paint.cap ?? SvgCap.round,
      join: paint.join ?? SvgJoin.round,
    );
    if (undeclared) {
      _undeclared.add(drawing);
      _hintsAtStroke = _hintsAtStroke || paint.hintsAtStroke;
    }
    if (_shapes.isEmpty && fills && !strokes) {
      _groundColour = paint.fill ?? 'black';
    } else {
      if (fills) _colours.add(paint.fill ?? 'black');
      if (strokes) _colours.add(paint.stroke!);
    }
    if (!fills && !strokes) {
      if (paint.stroke == null && alpha * paint.strokeOpacity >= _invisible) {
        _unstroked.add(drawing);
      }
      return;
    }

    SvgShape shape({
      required bool fill,
      required bool stroke,
      required double opacity,
    }) => SvgShape(
      data,
      transform: drawing.transform,
      fill: fill,
      stroke: stroke,
      evenOdd: paint.evenOdd,
      strokeWidth: stroke ? (paint.width ?? 1) * transform.scale : null,
      cap: paint.cap ?? SvgCap.butt,
      join: paint.join ?? SvgJoin.miter,
      opacity: opacity.clamp(0.0, 1.0),
    );

    if (fills && strokes && (fillAlpha - strokeAlpha).abs() > 1e-3) {
      // A tinted fill under a full-strength outline: two inks, two shapes.
      _shapes
        ..add(shape(fill: true, stroke: false, opacity: fillAlpha))
        ..add(shape(fill: false, stroke: true, opacity: strokeAlpha));
    } else {
      _shapes.add(
        shape(
          fill: fills,
          stroke: strokes,
          opacity: fills ? fillAlpha : strokeAlpha,
        ),
      );
    }
  }

  _Node? _lookUp(String? href) {
    if (href == null || !href.startsWith('#')) return null;
    if (_byId == null) {
      final index = _byId = <String, _Node>{};
      void walk(_Node node) {
        final id = node.attributes['id'];
        if (id != null) index.putIfAbsent(id, () => node);
        node.children.forEach(walk);
      }

      walk(_document);
    }
    return _byId![href.substring(1)];
  }

  /// The outline of a drawable element as path data, or null for anything that
  /// draws nothing. Primitives start and run the way the SVG specification
  /// says they do, so a pen drawing one on travels the way a browser's would.
  String? _outline(String name, Map<String, String> a) {
    double across(String key, [double otherwise = 0]) =>
        _length(a[key], otherwise, _boxWidth);
    double down(String key, [double otherwise = 0]) =>
        _length(a[key], otherwise, _boxHeight);

    switch (name) {
      case 'path':
        final d = a['d'];
        return d == null || d.trim().isEmpty ? null : d;

      case 'line':
        return 'M${_f(across('x1'))} ${_f(down('y1'))}'
            'L${_f(across('x2'))} ${_f(down('y2'))}';

      case 'polyline' || 'polygon':
        final p = _numbers(a['points'] ?? '');
        if (p.length < 4) return null;
        final out = StringBuffer('M${_f(p[0])} ${_f(p[1])}');
        for (var i = 3; i < p.length; i += 2) {
          out.write('L${_f(p[i - 1])} ${_f(p[i])}');
        }
        if (name == 'polygon') out.write('Z');
        return out.toString();

      case 'circle':
        final r = across('r');
        return r <= 0 ? null : _ellipse(across('cx'), down('cy'), r, r);

      case 'ellipse':
        final rx = across('rx'), ry = down('ry');
        return rx <= 0 || ry <= 0
            ? null
            : _ellipse(across('cx'), down('cy'), rx, ry);

      case 'rect':
        final x = across('x'), y = down('y');
        final w = across('width'), h = down('height');
        if (w <= 0 || h <= 0) return null;
        // One missing radius takes the other's value; both stop at half a side.
        final rx = math.min(across('rx', down('ry')), w / 2);
        final ry = math.min(down('ry', across('rx')), h / 2);
        final r = x + w, b = y + h;
        if (rx <= 0 || ry <= 0) {
          return 'M${_f(x)} ${_f(y)}H${_f(r)}V${_f(b)}H${_f(x)}Z';
        }
        final arc = 'A${_f(rx)} ${_f(ry)} 0 0 1 ';
        return 'M${_f(x + rx)} ${_f(y)}H${_f(r - rx)}'
            '$arc${_f(r)} ${_f(y + ry)}V${_f(b - ry)}'
            '$arc${_f(r - rx)} ${_f(b)}H${_f(x + rx)}'
            '$arc${_f(x)} ${_f(b - ry)}V${_f(y + ry)}'
            '$arc${_f(x + rx)} ${_f(y)}Z';
    }
    return null;
  }

  static String _ellipse(double cx, double cy, double rx, double ry) {
    final arc = 'A${_f(rx)} ${_f(ry)} 0 0 1 ';
    return 'M${_f(cx + rx)} ${_f(cy)}'
        '$arc${_f(cx)} ${_f(cy + ry)}'
        '$arc${_f(cx - rx)} ${_f(cy)}'
        '$arc${_f(cx)} ${_f(cy - ry)}'
        '$arc${_f(cx + rx)} ${_f(cy)}Z';
  }

  static String _f(double v) => '${SvgIcon._tidy(v)}';

  /// How opaque a paint value is. The colour itself does not matter, since the
  /// engine tints the whole glyph.
  static double _alphaOf(String? paint) {
    if (paint == null || paint == 'none' || paint == 'transparent') return 0;
    if (paint.startsWith('#')) {
      final digits = switch (paint.length) {
        5 => paint[4] * 2, // #rgba
        9 => paint.substring(7), // #rrggbbaa
        _ => 'ff',
      };
      return (int.tryParse(digits, radix: 16) ?? 255) / 255;
    }
    // rgba(r, g, b, a) or rgb(r g b / a), and the same for hsl.
    final parts = _colorFunction.firstMatch(paint)?.group(1)!.trim();
    final alpha = parts?.split(RegExp(r'[\s,/]+')).elementAtOrNull(3);
    return _fraction(alpha, 1);
  }

  static final RegExp _colorFunction = RegExp(
    r'^(?:rgb|hsl)a?\(([^)]*)\)$',
    caseSensitive: false,
  );

  static double _fraction(String? value, double otherwise) {
    if (value == null) return otherwise;
    final percent = value.endsWith('%');
    final v = double.tryParse(
      percent ? value.substring(0, value.length - 1) : value,
    );
    if (v == null) return otherwise;
    return (percent ? v / 100 : v).clamp(0.0, 1.0);
  }

  /// A length in user units. A percentage is of [whole]; a unit suffix is
  /// dropped, which is exact for `px` and all an icon ever carries.
  static double _length(String? value, double otherwise, [double whole = 24]) {
    if (value == null) return otherwise;
    final m = _number.matchAsPrefix(value.trim());
    final v = m == null ? null : double.tryParse(m.group(0)!);
    if (v == null || !v.isFinite) return otherwise;
    return value.trimRight().endsWith('%') ? v / 100 * whole : v;
  }

  /// Elements whose content is machinery rather than drawing.
  static const Set<String> _hidden = <String>{
    'defs',
    'clippath',
    'mask',
    'symbol',
    'pattern',
    'marker',
    'filter',
    'lineargradient',
    'radialgradient',
    'style',
    'script',
    'title',
    'desc',
    'metadata',
    'text',
    'image',
    'foreignobject',
  };
}
