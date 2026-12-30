import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/src/svg/svg_icon.dart';

SvgIcon parse(String body, {String root = 'viewBox="0 0 24 24"'}) =>
    SvgIcon.parse('<svg $root>$body</svg>');

List<String> paths(String body, {String root = 'viewBox="0 0 24 24"'}) =>
    parse(body, root: root).shapes.map((s) => s.data).toList();

void main() {
  group('what counts as drawing', () {
    test('every visible path, in document order', () {
      final icon = parse(
        '<path d="M1 1L2 2" stroke="#000"/><path d="M3 3L4 4" stroke="#000"/>',
      );
      expect(icon.shapes.map((s) => s.data), ['M1 1L2 2', 'M3 3L4 4']);
      expect(icon.viewBox, 24);
      expect(icon.isFill, isFalse);
    });

    test('nothing inside defs, clip paths, masks, symbols or patterns', () {
      for (final tag in ['defs', 'clipPath', 'mask', 'symbol', 'pattern']) {
        expect(
          paths(
            '<$tag id="x"><path d="M9 9h1" fill="#fff"/></$tag>'
            '<path d="M1 1L2 2" stroke="#000"/>',
          ),
          ['M1 1L2 2'],
          reason: tag,
        );
      }
    });

    test('machinery nested in itself still ends where it should', () {
      expect(
        paths(
          '<defs><defs><path d="M9 9h1"/></defs><path d="M8 8h1"/></defs>'
          '<path d="M1 1L2 2" stroke="#000"/>',
        ),
        ['M1 1L2 2'],
      );
    });

    test('paint inside machinery says nothing about the icon', () {
      final icon = parse(
        '<mask id="m"><path d="M0 0h24" stroke="#fff"/></mask>'
        '<path d="M1 1h2z" fill="#000"/>',
      );
      expect(icon.isFill, isTrue);
    });

    test('the invisible box some sets put around every icon is dropped', () {
      expect(
        paths(
          '<path stroke="none" d="M0 0h24v24H0z" fill="none"/>'
          '<path d="M4 12h16"/>',
          root:
              'viewBox="0 0 24 24" fill="none" stroke="currentColor" '
              'stroke-width="2"',
        ),
        ['M4 12h16'],
      );
      expect(
        paths(
          '<rect width="24" height="24" opacity="0"/><path d="M2 2h4v4z"/>',
        ),
        ['M2 2h4v4z'],
      );
      expect(
        paths(
          '<path fill="#fff" fill-opacity=".01" d="M0 0h24v24H0z"/>'
          '<path stroke="#000" d="M4 12h16"/>',
        ),
        ['M4 12h16'],
      );
    });

    test('nor is the artboard under it, in a colour of its own', () {
      const icon = '<path stroke="currentColor" d="M4 12h16"/>';
      for (final board in [
        '<rect width="24" height="24" fill="white"/>',
        '<path fill="#fff" d="M0 0h24v24H0z"/>',
        '<path fill="#fff" d="M24 0v24H0V0"/>',
        '<rect x="-1" y="-1" width="26" height="26" fill="#eee"/>',
        '<g transform="scale(2)"><rect width="12" height="12" fill="red"/></g>',
        '<rect width="100%" height="100%"/>',
      ]) {
        expect(paths('$board$icon'), ['M4 12h16'], reason: board);
      }
      const root = 'viewBox="-2 0 16 24"';
      expect(
        paths(
          '<rect x="-2" width="16" height="24" fill="white"/>$icon',
          root: root,
        ),
        ['M4 12h16'],
      );
      // As Figma writes it: what is cut out of the icon is in that colour as well.
      expect(
        paths(
          '<rect width="24" height="24" fill="white"/>'
          '<path fill="#22C55E" d="M3 3h18v18H3z"/>'
          '<path stroke="white" d="M8 12L11 15L16 9"/>',
        ),
        ['M3 3h18v18H3z', 'M8 12L11 15L16 9'],
      );
    });

    test('but anything else of that kind is part of it', () {
      const icon = '<path stroke="currentColor" d="M4 12h16"/>';
      for (final shape in [
        '<rect width="24" height="24" rx="4" fill="white"/>', // a badge
        '<rect width="24" height="22" fill="white"/>',
        '<path fill="white" d="M0 0h24v12H12v12H0z"/>',
        '<path fill="white" d="M0 0h24v24H10z"/>',
        '<path fill="white" d="M0 0h24v24H0zM4 4h9v9H4z"/>',
        '<circle cx="12" cy="12" r="20" fill="white"/>',
        '<rect width="24" height="24" fill="white" stroke="red"/>',
        '<rect width="24" height="24" fill="currentColor"/>',
        '<rect width="24" height="24" fill="white" opacity=".3"/>', // a tint
        '$icon<rect width="24" height="24" fill="white"/>',
      ]) {
        expect(paths('$shape$icon').length, greaterThan(1), reason: shape);
      }
      // One that cannot be read is for whoever draws it to complain of.
      expect(paths('<path fill="white" d="M0 0Lx"/>$icon'), hasLength(2));
      // There has to be something on it, too.
      expect(paths('<rect width="24" height="24" fill="white"/>'), isNotEmpty);
    });

    test('display, visibility and zero widths hide', () {
      expect(paths('<path display="none" d="M1 1h1z" fill="red"/>'), isEmpty);
      expect(
        paths('<g display="none"><path d="M1 1h1z" fill="red"/></g>'),
        isEmpty,
      );
      expect(
        paths(
          '<g visibility="hidden"><path d="M1 1h1z" fill="red"/>'
          '<path visibility="visible" d="M2 2h1z" fill="red"/></g>',
        ),
        ['M2 2h1z'],
      );
      expect(
        paths('<path fill="none" stroke="red" stroke-width="0" d="M1 1h1"/>'),
        isEmpty,
      );
    });
  });

  group('ink', () {
    SvgShape one(String attributes, {String root = 'viewBox="0 0 24 24"'}) =>
        parse('<path d="M1 1h2v2z" $attributes/>', root: root).shapes.single;

    test('fills, strokes and both', () {
      expect(one('fill="red"').fill, isTrue);
      expect(one('fill="red"').stroke, isFalse);
      expect(one('fill="none" stroke="red"').fill, isFalse);
      expect(one('fill="none" stroke="red"').stroke, isTrue);
      final both = one('fill="red" stroke="red"');
      expect((both.fill, both.stroke), (true, true));
    });

    test('is inherited, and overridden', () {
      const root = 'viewBox="0 0 24 24" fill="none" stroke="red"';
      expect(one('', root: root).stroke, isTrue);
      expect(one('fill="red" stroke="none"', root: root).fill, isTrue);
      expect(one('fill="red" stroke="none"', root: root).stroke, isFalse);
    });

    test('a stroke with no word about its fill is a line drawing', () {
      final s = one('stroke="red"');
      expect((s.fill, s.stroke), (false, true));
    });

    test('no stroke, and no word about a fill, is a black shape', () {
      final s = parse('<path d="M4 4h16v16H4z" stroke="none"/>').shapes.single;
      expect((s.fill, s.stroke, s.opacity), (true, false, 1));
    });

    test('a colour brings its own opacity, however it is spelled', () {
      double? alpha(String color) =>
          parse(
            '<path d="M1 1h9v9z" fill="$color"/>',
          ).shapes.where((s) => s.fill).map((s) => s.opacity).firstOrNull;
      for (final solid in [
        'red',
        '#f00',
        '#ff0000',
        '#ff0000ff',
        'rgb(1, 2, 3)',
        'rgb(1 2 3)',
        'hsl(120, 50%, 50%)',
        'url(#gradient)',
        'currentColor',
      ]) {
        expect(alpha(solid), 1, reason: solid);
      }
      for (final half in [
        '#ff000080',
        'rgba(1, 2, 3, .5)',
        'rgb(1 2 3 / 50%)',
        'RGBA(1,2,3,0.5)',
        'hsla(120, 50%, 50%, 0.5)',
      ]) {
        expect(alpha(half), closeTo(0.5, 0.01), reason: half);
      }
      expect(alpha('#f008'), closeTo(8 / 15, 1e-9));
      for (final none in ['none', 'transparent', '#0000', 'rgba(0,0,0,0)']) {
        expect(alpha(none), isNull, reason: none);
      }
    });

    test('the pen: width, caps and joins, with the defaults SVG gives them', () {
      final s = one(
        'fill="none" stroke="red" stroke-width="1.5px" stroke-linecap="square" '
        'stroke-linejoin="bevel"',
      );
      expect(
        (s.strokeWidth, s.cap, s.join),
        (1.5, SvgCap.square, SvgJoin.bevel),
      );
      final plain = one('fill="none" stroke="red"');
      expect(
        (plain.strokeWidth, plain.cap, plain.join),
        (1, SvgCap.butt, SvgJoin.miter),
      );
    });

    test('opacity multiplies down the tree', () {
      final s =
          parse(
            '<g opacity=".5"><path opacity="50%" fill="red" d="M1 1h1z"/></g>',
          ).shapes.single;
      expect(s.opacity, closeTo(0.25, 1e-9));
    });

    test('a tinted fill under a full outline is two inks', () {
      final shapes =
          parse(
            '<path d="M1 1h2v2z" fill="red" fill-opacity=".16" stroke="red"/>',
          ).shapes;
      expect(shapes, hasLength(2));
      expect((shapes[0].fill, shapes[0].opacity), (true, 0.16));
      expect((shapes[1].stroke, shapes[1].opacity), (true, 1.0));
    });

    test('even-odd is per shape', () {
      expect(one('fill="red" fill-rule="evenodd"').evenOdd, isTrue);
      expect(one('fill="red"').evenOdd, isFalse);
    });
  });

  group('a document that names no paint', () {
    test('is a silhouette if its outlines come back to where they began', () {
      expect(parse('<path d="M4 4h16v16H4z"/>').isFill, isTrue);
      // Optimizers strip the z: ending where it started is enough.
      expect(parse('<path d="M4 4h16v16H4V4"/>').isFill, isTrue);
    });

    test('so is a logo that leaves its last short edge to the fill', () {
      const open = 'M4 20L12 4l8 16-5.5-.5L8 19.5';
      expect(parse('<path d="$open"/>').isFill, isTrue);
      // But not where anything about it speaks of a line.
      for (final hint in ['stroke-width="2"', 'class="line"']) {
        expect(parse('<path $hint d="$open"/>').isFill, isFalse, reason: hint);
      }
    });

    test('and a file is as solid as anything would show it', () {
      const file = 'xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"';
      const triangle = '<path d="M8 5l10 7-10 7"/>';
      expect(parse(triangle, root: file).isFill, isTrue);
      // Written into the code of an app, it need not mean that.
      expect(parse(triangle).isFill, isFalse);
      expect(
        parse('<path class="line" d="M8 5l10 7-10 7"/>', root: file).isFill,
        isFalse,
      );
      // It would show nothing of these.
      for (final d in ['M4 12h16', 'M4 12h16z', 'M4 12h16M12 17h.01']) {
        expect(parse('<path d="$d"/>', root: file).isFill, isFalse, reason: d);
      }
    });

    test('whichever way round it is drawn, or both', () {
      for (final d in [
        'M4 4L20 20H4L20 4z', // an hourglass
        'M20 12A8 8 0 1 0 4 12A8 8 0 1 0 20 12',
        'M20 12A8 8 0 1 1 4 12A8 8 0 1 1 20 12z',
      ]) {
        expect(parse('<path d="$d"/>').isFill, isTrue, reason: d);
      }
    });

    test('is a line drawing if they do not, in the house style', () {
      final s = parse('<path d="M4 12h16M12 17h.01"/>').shapes.single;
      expect((s.fill, s.stroke), (false, true));
      expect((s.strokeWidth, s.cap), (null, SvgCap.round));
    });

    test('keeps whatever it does say about the pen', () {
      final s =
          parse(
            '<path d="M4 12h16" stroke-width="3" stroke-linecap="square"/>',
          ).shapes.single;
      expect((s.stroke, s.strokeWidth, s.cap), (true, 3.0, SvgCap.square));
    });

    test('an unpainted shape among painted ones is the black fill SVG means', () {
      final shapes =
          parse(
            '<path d="M4 12h16" fill="none" stroke="red"/><path d="M8 8l4 4-4 4"/>',
          ).shapes;
      expect(shapes[1].fill, isTrue);
    });

    test('outlines waiting for a stroke from CSS show rather than vanish', () {
      final icon = parse(
        '<path d="M4 12h16"/>',
        root: 'viewBox="0 0 24 24" fill="none"',
      );
      expect(icon.shapes.single.stroke, isTrue);
    });
  });

  group('primitives become paths', () {
    String only(String element) => paths(element).single;

    test('line, polyline, polygon', () {
      expect(
        only('<line x1="1" y1="2" x2="3" y2="4" stroke="r"/>'),
        'M1 2L3 4',
      );
      expect(
        only('<polyline points="1,2 3,4 5 6" stroke="r"/>'),
        'M1 2L3 4L5 6',
      );
      expect(only('<polygon points="1 2 3 4 5 6"/>'), 'M1 2L3 4L5 6Z');
      expect(paths('<polyline points="1 2" stroke="r"/>'), isEmpty);
    });

    test('circle and ellipse start at three o\'clock and run clockwise', () {
      expect(
        only('<circle cx="12" cy="12" r="3"/>'),
        'M15 12A3 3 0 0 1 12 15A3 3 0 0 1 9 12A3 3 0 0 1 12 9A3 3 0 0 1 15 12Z',
      );
      expect(
        only('<ellipse cx="12" cy="12" rx="4" ry="2"/>'),
        startsWith('M16 12A4 2 0 0 1 12 14'),
      );
      expect(paths('<circle cx="12" cy="12" r="0"/>'), isEmpty);
    });

    test('rect, square and rounded', () {
      expect(only('<rect x="1" y="2" width="3" height="4"/>'), 'M1 2H4V6H1Z');
      final rounded = only('<rect x="2" y="2" width="8" height="6" rx="1"/>');
      expect(rounded, startsWith('M3 2H9A1 1 0 0 1 10 3V7'));
      // One radius stands in for the other, and neither passes half a side.
      expect(
        only('<rect width="8" height="6" ry="1"/>'),
        only('<rect width="8" height="6" rx="1" ry="1"/>'),
      );
      expect(
        only('<rect width="8" height="4" rx="99"/>'),
        only('<rect width="8" height="4" rx="4" ry="2"/>'),
      );
      expect(paths('<rect width="0" height="4"/>'), isEmpty);
    });

    test('percentages are of the box', () {
      expect(only('<rect width="100%" height="50%"/>'), 'M0 0H24V12H0Z');
    });
  });

  group('transforms', () {
    (double, double) apply(String transform, double x, double y) {
      final m = SvgTransform.parse(transform);
      return (m.a * x + m.c * y + m.e, m.b * x + m.d * y + m.f);
    }

    void lands(String transform, double x, double y) {
      final (gx, gy) = apply(transform, 3, 4);
      expect(gx, closeTo(x, 1e-9), reason: transform);
      expect(gy, closeTo(y, 1e-9), reason: transform);
    }

    test('each function', () {
      lands('translate(1 2)', 4, 6);
      lands('translate(1)', 4, 4);
      lands('scale(2)', 6, 8);
      lands('scale(2,3)', 6, 12);
      lands('rotate(90)', -4, 3);
      lands('rotate(90 3 4)', 3, 4);
      lands('matrix(1 0 0 1 5 6)', 8, 10);
      lands('skewX(45)', 7, 4);
      lands('skewY(45)', 3, 7);
    });

    test('a list applies right to left', () {
      lands('translate(10 0) scale(2)', 16, 8);
      lands('scale(2) translate(10 0)', 26, 8);
    });

    test('groups nest, and scale the stroke with them', () {
      final s =
          parse(
            '<g transform="translate(2 0)"><g transform="scale(2)">'
            '<path fill="none" stroke="red" stroke-width="1" d="M1 1h1"/></g></g>',
          ).shapes.single;
      expect(s.strokeWidth, 2);
      expect((s.transform!.a, s.transform!.e), (2, 2));
    });

    test('rubbish leaves things where they are', () {
      expect(SvgTransform.parse('wobble(3)').isIdentity, isTrue);
      expect(SvgTransform.parse('').isIdentity, isTrue);
    });
  });

  group('styles', () {
    test('inline style beats the attribute', () {
      final s =
          parse(
            '<path d="M1 1h1" fill="red" style="fill:none; stroke: blue;'
            'stroke-width:3"/>',
          ).shapes.single;
      expect((s.fill, s.stroke, s.strokeWidth), (false, true, 3.0));
    });

    test('a stylesheet with classes, as Illustrator writes it', () {
      final icon = parse(
        '<defs><style>.cls-1,.cls-2{fill:none;stroke:#000;stroke-width:2px}'
        '.cls-2{stroke-width:1px}/* note */</style></defs>'
        '<path class="cls-1" d="M1 1h1"/><path class="cls-2" d="M2 2h1"/>',
      );
      expect(icon.shapes.map((s) => s.strokeWidth), [2, 1]);
      expect(icon.shapes.every((s) => s.stroke && !s.fill), isTrue);
    });

    test('the more specific rule wins, then the later one', () {
      final s =
          parse(
            '<style>path{fill:none;stroke:red;stroke-width:1}'
            '#a{stroke-width:4}.b{stroke-width:2}.c{stroke-width:3}</style>'
            '<path class="b c" d="M1 1h1"/><path id="a" class="b" d="M2 2h1"/>',
          ).shapes;
      expect(s.map((s) => s.strokeWidth), [3, 4]);
    });

    test('rules it cannot apply are skipped, not misapplied', () {
      final s =
          parse(
            '<style>@media print{path{fill:none}} g > path{fill:none}'
            'path:hover{fill:none}</style><path fill="red" d="M1 1h1v1z"/>',
          ).shapes.single;
      expect(s.fill, isTrue);
    });
  });

  group('references', () {
    test('use draws what it points at, moved', () {
      final s =
          parse(
            '<defs><path id="p" d="M1 1h1"/></defs>'
            '<use href="#p" x="5" y="6" fill="none" stroke="red"/>',
          ).shapes.single;
      expect((s.data, s.transform!.e, s.transform!.f), ('M1 1h1', 5, 6));
      expect(s.stroke, isTrue);
    });

    test('symbols, the old xlink spelling, and dead links', () {
      expect(
        paths(
          '<symbol id="s"><path d="M1 1h1z"/></symbol>'
          '<use xlink:href="#s"/><use href="#nowhere"/><use/>',
        ),
        ['M1 1h1z'],
      );
    });

    test('a symbol has paint of its own, and a box that is fitted in', () {
      final s =
          parse(
            '<symbol id="s" viewBox="10 10 48 24" fill="none" stroke="red" '
            'stroke-width="4"><path d="M10 10h48"/></symbol>'
            '<use href="#s" x="2" y="2" width="12" height="12"/>',
          ).shapes.single;
      expect((s.fill, s.stroke, s.strokeWidth), (false, true, 1));
      // 48 by 24 goes into 12 by 12 at a quarter of the size, half way down.
      final m = s.transform!;
      expect((m.a, m.d), (0.25, 0.25));
      expect((m.a * 10 + m.e, m.d * 10 + m.f), (2, 5));
    });

    test('so does an svg within the svg', () {
      final s =
          parse(
            '<svg x="12" width="12" height="12" viewBox="0 0 24 24">'
            '<path d="M0 0h24" stroke="red"/></svg>',
          ).shapes.single;
      expect((s.transform!.a, s.transform!.e, s.transform!.f), (0.5, 12, 0));
    });

    test('what uses itself, by whatever way, is not drawn', () {
      for (final loop in [
        '<g id="a"><use href="#a" x="3"/></g>',
        '<use id="a" href="#a"/>',
        '<g id="a"><g><use href="#b"/></g></g><g id="b"><use href="#a"/></g>',
      ]) {
        expect(paths('$loop<path d="M1 1h1z"/>'), ['M1 1h1z'], reason: loop);
      }
      // Only the use is left out, and not what is around it.
      expect(paths('<g id="a"><path d="M1 1h1z"/><use href="#a" x="3"/></g>'), [
        'M1 1h1z',
      ]);
    });

    test('a few lines that unfold into millions are refused', () {
      final doubling = StringBuffer('<path id="a0" d="M1 1h1z"/>');
      for (var i = 1; i < 30; i++) {
        doubling.write(
          '<g id="a$i"><use href="#a${i - 1}"/><use href="#a${i - 1}"/></g>',
        );
      }
      expect(() => parse('$doubling'), throwsFormatException);
    });
  });

  group('the box', () {
    test('an offset origin moves to zero', () {
      final icon = parse('<path d="M0 0z"/>', root: 'viewBox="-4 -2 24 24"');
      final m = icon.shapes.single.transform!;
      expect((icon.viewBox, m.e, m.f), (24, 4, 2));
    });

    test('an oblong one is centred in a square', () {
      final icon = parse('<path d="M0 0z"/>', root: 'viewBox="0,0,32,16"');
      final m = icon.shapes.single.transform!;
      expect((icon.viewBox, m.e, m.f), (32, 0, 8));
    });

    test('width and height stand in, and then 24', () {
      expect(parse('', root: 'width="16px" height="16"').viewBox, 16);
      expect(parse('', root: 'width="20"').viewBox, 20);
      expect(parse('', root: '').viewBox, 24);
      expect(parse('', root: 'viewBox="0 0 0 0"').viewBox, 24);
      expect(parse('', root: 'viewBox="nonsense"').viewBox, 24);
    });
  });

  group('markup as it is found in the wild', () {
    test('prolog, doctype with a subset, comments and CDATA', () {
      final icon = SvgIcon.parse('''
<?xml version="1.0"?>
<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "svg11.dtd" [
  <!ENTITY ns "http://www.w3.org/2000/svg">
]>
<!-- <svg viewBox="0 0 1 1"><path d="M9 9h9z"/></svg> -->
<svg viewBox="0 0 24 24"><title>A &lt;b&gt;</title>
  <style><![CDATA[ .a { fill: none; stroke: red } ]]></style>
  <path class="a" d="M1 1h1"/>
</svg>''');
      expect(icon.shapes.single.data, 'M1 1h1');
      expect(icon.shapes.single.stroke, isTrue);
    });

    test('a doctype that takes its time to end', () {
      final icon = SvgIcon.parse(
        '<!DOCTYPE svg [ <!ENTITY a "b"> ] >'
        '<svg viewBox="0 0 24 24"><path d="M1 1h9v9z"/></svg>',
      );
      expect(icon.shapes, hasLength(1));
    });

    test('an import or a charset does not take the next rule with it', () {
      final s =
          parse(
            '<style>@charset "utf-8"; @import url("x.css");\n'
            '.a { fill: none; stroke: red } @media print { .a { stroke: none } }'
            '</style><path class="a" d="M1 1h9v9z"/>',
          ).shapes.single;
      expect((s.fill, s.stroke), (false, true));
    });

    test('single quotes, no quotes, loose spacing, prefixes', () {
      expect(paths("<path fill='red' d='M1 1h1z' />"), ['M1 1h1z']);
      expect(paths('<path fill=red d=M1,1h1z/>'), ['M1,1h1z']);
      expect(paths('<path fill = "red"\n d\t=\n"M1 1h1z"></path>'), [
        'M1 1h1z',
      ]);
      expect(
        SvgIcon.parse(
          '<svg:svg viewBox="0 0 9 9"><svg:path d="M1 1h1z"/></svg:svg>',
        ).viewBox,
        9,
      );
    });

    test('a > inside an attribute does not end the tag', () {
      expect(paths('<path data-x="a>b" d="M1 1h1z"/>'), ['M1 1h1z']);
    });

    test('entities in attributes', () {
      expect(paths('<path d="M1&#32;1&#x20;h1z"/>'), ['M1 1 h1z']);
      // One that stands for nothing stays as it is.
      for (final odd in ['&#x110000;', '&nosuch;']) {
        expect(paths('<path d="M1 1h1z$odd"/>'), ['M1 1h1z$odd']);
      }
    });

    test('CDATA wherever it stands', () {
      expect(paths('<![CDATA[<path d="M9 9h9z"/>]]><path d="M1 1h1z"/>'), [
        'M1 1h1z',
      ]);
    });

    test('a width beyond all numbers is none', () {
      final s =
          parse(
            '<path stroke="red" stroke-width="1e400" d="M1 1h9"/>',
          ).shapes.single;
      expect(s.strokeWidth, 1);
    });

    test('declarations that insist', () {
      final s =
          parse(
            '<path style="fill:none!important; stroke-width: 3 '
            '!important" stroke="red" d="M1 1h9"/>',
          ).shapes.single;
      expect((s.fill, s.stroke, s.strokeWidth), (false, true, 3));
    });

    test('tags left open, closed twice, or cut off', () {
      expect(paths('<g><path d="M1 1h1z">'), ['M1 1h1z']);
      expect(paths('</g></g><path d="M1 1h1z"/>'), ['M1 1h1z']);
      expect(SvgIcon.parse('<svg><path d="M1 1h1z').shapes, hasLength(1));
      expect(SvgIcon.parse('').shapes, isEmpty);
      expect(SvgIcon.parse('<').shapes, isEmpty);
    });

    test('a fragment without a root', () {
      expect(SvgIcon.parse('<path d="M1 1h1z"/>').shapes, hasLength(1));
    });

    test('nested as deep as anyone would, but no deeper', () {
      String nested(int deep) => '${'<g>' * deep}<path d="M1 1h1z"/>';
      expect(paths(nested(150)), ['M1 1h1z']);
      expect(() => paths(nested(100000)), throwsFormatException);
    });

    test('no file takes long to read, however it is made', () {
      String icon(String inside) => '<svg viewBox="0 0 24 24">$inside</svg>';
      const shape = '<path fill="red" d="M1 1h1z"/>';
      const n = 40000;
      final chain = <String>[
        for (var i = 0; i < 20000; i++)
          '<g id="a$i"><use href="#a${i + 1}"/></g>',
      ];
      final files = <String, String>{
        'a colour': icon('<path d="M1 1h1z" fill="rgb(${' ' * 4000}x"/>'),
        'a colour for many': icon(
          '<g fill="rgb(${' ' * n}x">${'<path d="M1 1h1z"/>' * 5000}</g>',
        ),
        'a transform': icon('<g transform="${'a' * n}">$shape</g>'),
        'half a transform': icon('<g transform="${'a(' * n}">$shape</g>'),
        'a style': icon('<g style="fill:${' ' * n}x">$shape</g>'),
        'comments': icon('<style>${'/* ' * n}</style>$shape'),
        'at-rules': icon('<style>${'@' * n}{}</style>$shape'),
        'styles': icon('${'<style></style>' * n}$shape'),
        'rules': icon('<style>${'g{}' * n}</style>${'<g/>' * n}'),
        'declarations': '${'<!a>' * n}${icon(shape)}',
        'uses of uses': icon('<defs>${chain.join()}</defs><use href="#a0"/>'),
        'uses of a lot': icon(
          '<defs><g id="a" class="${'a ' * n}"/></defs>'
          '${'<use href="#a"/>' * n}',
        ),
      };
      files.forEach((name, markup) {
        final clock = Stopwatch()..start();
        try {
          SvgIcon.parse(markup);
        } on FormatException {
          // As good an answer as any.
        }
        expect(clock.elapsedMilliseconds, lessThan(2000), reason: name);
      });
    });

    test('never hangs or throws on mangled input', () {
      const seed =
          '<svg viewBox="0 0 24 24"><style>.a{fill:none}</style><g '
          "transform='rotate(4)'><path class=\"a\" d='M1 1h2'/><!-- c --></g>"
          '<use href="#x"/></svg>';
      final random = math.Random(1);
      for (var i = 0; i < 3000; i++) {
        final chars = seed.split('');
        for (var k = 0; k < 1 + random.nextInt(6); k++) {
          final at = random.nextInt(chars.length);
          switch (random.nextInt(3)) {
            case 0:
              chars.removeAt(at);
            case 1:
              chars.insert(at, '<>"\'=/ &;{}#-!['[random.nextInt(15)]);
            case 2:
              chars[at] = seed[random.nextInt(seed.length)];
          }
        }
        SvgIcon.parse(chars.join());
      }
    });
  });

  group('manifests', () {
    SvgIcon roundTrip(SvgIcon icon) => SvgIcon.fromManifest(
      json.decode(json.encode(icon.toManifest())) as Map<String, Object?>,
    );

    test('a plain icon stays plain', () {
      final icon = parse(
        '<path d="M4 12h16"/>',
        root:
            'viewBox="0 0 24 24" fill="none" stroke="red" stroke-width="2" '
            'stroke-linecap="round" stroke-linejoin="round"',
      );
      expect(
        json.encode(icon.toManifest()),
        '{"vb":24,"fill":false,"sw":2,"d":["M4 12h16"]}',
      );
    });

    test('nothing is lost on the way through', () {
      final icon = parse(
        '<g transform="rotate(30)"><path opacity=".2" fill="red" '
        'fill-rule="evenodd" d="M1 1h1z"/></g>'
        '<path fill="none" stroke="red" stroke-width="1.5" d="M2 2h1"/>'
        '<path fill="red" stroke="red" stroke-width="3" '
        'stroke-linejoin="bevel" d="M3 3h1z"/>',
        root: 'viewBox="0 0 20 20"',
      );
      final back = roundTrip(icon);
      expect(back.viewBox, icon.viewBox);
      for (var i = 0; i < icon.shapes.length; i++) {
        final a = icon.shapes[i], b = back.shapes[i];
        expect(b.data, a.data);
        expect((b.fill, b.stroke, b.evenOdd), (a.fill, a.stroke, a.evenOdd));
        expect((b.opacity, b.strokeWidth), (a.opacity, a.strokeWidth));
        expect(b.transform?.a, a.transform?.a);
        expect(b.transform?.f, a.transform?.f);
        if (a.stroke) expect((b.cap, b.join), (a.cap, a.join));
      }
    });

    test('one written by an earlier release still reads', () {
      final icon = SvgIcon.fromManifest(
        json.decode('{"vb": 16, "fill": true, "d": ["M1 1h1z"]}')
            as Map<String, Object?>,
      );
      expect((icon.viewBox, icon.isFill), (16, true));
      final outline = SvgIcon.fromManifest(
        json.decode('{"vb": 24, "fill": false, "d": ["M1 1h1"]}')
            as Map<String, Object?>,
      );
      final s = outline.shapes.single;
      expect((s.stroke, s.strokeWidth, s.cap), (true, null, SvgCap.round));
    });

    test('a box without a size is refused', () {
      for (final box in <double>[0, -24, double.infinity, double.nan]) {
        expect(
          () => SvgIcon.fromManifest({
            'vb': box,
            'd': <Object?>['M1 1h1'],
          }),
          throwsFormatException,
          reason: '$box',
        );
      }
    });

    test('an entry that is not one says so', () {
      expect(
        () => SvgIcon.fromManifest({
          'vb': 24,
          'd': <Object?>[42],
        }),
        throwsFormatException,
      );
    });
  });
}
