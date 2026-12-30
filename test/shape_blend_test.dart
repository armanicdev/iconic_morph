import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph/src/icon_contour.dart';
import 'package:iconic_morph/src/morph/likeness.dart';
import 'package:iconic_morph/src/morph/shape_blend.dart';
import 'package:iconic_morph/src/polybezier.dart';

List<IconPiece> _read(String attributes, String shapes) =>
    IconGeometry.parse(
      '<svg viewBox="0 0 24 24" $attributes>$shapes</svg>',
    ).pieces;

List<IconPiece> _lines(String d) => _read(
  'fill="none" stroke="red" stroke-width="2" stroke-linecap="round" '
      'stroke-linejoin="round"',
  '<path d="$d"/>',
);

List<IconPiece> _solids(List<String> all) => _read(
  'fill="red" fill-rule="evenodd"',
  [for (final d in all) '<path d="$d"/>'].join(),
);

void main() {
  group('what is left of a line', () {
    const near = 0.25;

    /// The widest gap that [parts] leave of [whole], and how many of them do. None if
    /// they are not what is left of it.
    (double, int)? gaps(String whole, String parts, [double tolerance = near]) {
      final found = LineGaps.find(
        _lines(whole).single.outline.curve,
        _lines(parts).map((part) => part.outline.curve),
        tolerance,
      );
      return found == null ? null : (found.$1.widest, found.$2.length);
    }

    void expectGaps(
      String whole,
      String parts,
      double widest,
      int n, [
      double tolerance = near,
    ]) {
      final found = gaps(whole, parts, tolerance);
      expect(found, isNotNull, reason: '$whole, $parts');
      expect(found!.$1, closeTo(widest, 0.01), reason: '$whole, $parts');
      expect(found.$2, n, reason: '$whole, $parts');
    }

    const line = 'M4 12h16';
    const ring = 'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18z';

    test('has gaps in it, and the widest counts', () {
      expectGaps(line, 'M4 12h5M15 12h5', 6, 2);
      expectGaps(line, 'M4 12h2M8 12h3M15 12h1M18 12h2', 4, 4);
      expectGaps(line, 'M4 12h2M11 12h3M15 12h1M18 12h2', 5, 4);
      // Whichever way they run, and in whatever order they come.
      expectGaps(line, 'M20 12h-5M4 12h5', 6, 2);
    });

    test('is short of an end, which counts for less', () {
      expectGaps(line, 'M4 12h8', 2, 1);
      expectGaps(line, 'M10 12h10', 1.5, 1);
      expectGaps(line, 'M5 12h10', 1.25, 1);
    });

    test('has a gap where a ring was started, too', () {
      const whole = 18 * math.pi;
      // From half past to three, and from three to a quarter to.
      expectGaps(ring, 'M12 21a9 9 0 0 0 9-9', whole * 3 / 4, 1);
      expectGaps(ring, 'M3 12a9 9 0 0 1 9-9', whole * 3 / 4, 1);
      // Over the top, where the ring begins.
      const slant = 9 * math.sqrt1_2;
      expectGaps(
        ring,
        'M${12 - slant} ${12 - slant}a9 9 0 0 1 ${2 * slant} 0',
        whole * 3 / 4,
        1,
      );
    });

    test('does not lie on top of itself', () {
      expect(gaps(line, 'M4 12h10M12 12h8'), isNull);
      expect(gaps(line, 'M4 12h10M6 12h4'), isNull);
      // Nor across the place where a ring begins.
      const slant = 9 * math.sqrt1_2;
      expect(
        gaps(
          ring,
          'M${12 - slant} ${12 - slant}a9 9 0 0 1 ${2 * slant} 0'
          'M3 12a9 9 0 0 1 9-9',
        ),
        isNull,
      );
    });

    test('may lie across the rest of the line', () {
      // The middle of it is where the line crosses itself.
      for (final part in const ['M6 18L18 6', 'M6 6L18 18']) {
        expectGaps(
          'M4 4L20 20H4L20 4',
          part,
          (math.sqrt(512) + 16 + math.sqrt(8)) / 4,
          1,
        );
      }
      // An end of it touches another stretch.
      expectGaps('M18 4v16h-12v-8h12', 'M18 12h-12v8', 28 / 4, 1);
      expectGaps('M18 4v16h-12v-8h12', 'M6 20v-8h12', 28 / 4, 1);
    });

    test('has to run along it, and be neither a dot nor all of it', () {
      expect(gaps(line, 'M12 6v12'), isNull);
      expect(gaps(line, 'M8 12h.5'), isNull);
      expect(gaps(line, 'M4 12h16'), isNull);
      expect(gaps(line, 'M4 13h8'), isNull);
      expectGaps(line, 'M4 13h8', 2, 1, 1.1);
    });
  });

  group('partners', () {
    Set<(int, int)> partners(List<IconPiece> from, List<IconPiece> to) =>
        PieceMatcher(from, to).match().toSet();

    String circle(double x, double y, double r, {double from = 0}) {
      final dx = r * math.cos(from), dy = r * math.sin(from);
      return 'M${x + dx} ${y + dy}A$r $r 0 0 1 ${x - dx} ${y - dy}'
          'A$r $r 0 0 1 ${x + dx} ${y + dy}z';
    }

    test('are the nearest rings, wherever those were started', () {
      for (var i = 0; i < 8; i++) {
        final from = i * math.pi / 4;
        expect(
          partners(
            _lines(circle(7, 12, 4)),
            _lines(circle(13, 12, 4) + circle(10, 12, 4, from: from)),
          ),
          {(0, 1)},
          reason: 'started at $i',
        );
        // A line that becomes a ring opens into it from wherever is best.
        expect(
          partners(
            _lines('M10.449 8.272A4 4 0 1 1 6.835 8.636'),
            _lines(circle(13, 12, 4) + circle(9, 12, 4, from: from)),
          ),
          {(0, 1)},
          reason: 'started at $i',
        );
      }
    });

    test('are rather of a kind than close', () {
      // An open line, and a ring that is a little closer.
      expect(
        partners(_lines('M6 8v8'), _lines('${circle(9, 12, 1.4)}M10.2 8v8')),
        {(0, 1)},
      );
      // A thin block, and the outline of one in the very same place.
      final mixed = _read(
        'fill="red"',
        '<path fill="none" stroke="red" stroke-width="2" d="M11 4v16h1v-16z"/>'
            '<path d="M11.8 4h1v16h-1z"/>',
      );
      expect(partners(_solids(['M11 4h1v16h-1z']), mixed), {(0, 1)});
      // And a long one would rather be long.
      expect(partners(_lines('M4 4h16'), _lines('M10 5h4M4 9h16')), {(0, 1)});
    });

    test('are a bar and a line, however the bar is drawn', () {
      // As a line, or as what goes round it. Either way it is not the ring.
      final both = _lines('${circle(12, 12, 9)}M9 9v6M15 9v6');
      for (final bars in const [
        'M8 4v16M16 4v16',
        'M8 4v16h1v-16zM15 4v16h1v-16z',
      ]) {
        expect(partners(_lines(bars), both), {(0, 1), (1, 2)}, reason: bars);
        expect(partners(both, _lines(bars)), {(1, 0), (2, 1)}, reason: bars);
      }
      expect(
        partners(
          _solids(['M8 4v16h1v-16z', 'M15 4v16h1v-16z']),
          _solids([circle(12, 12, 9), 'M8 9v6h1v-6z', 'M15 9v6h1v-6z']),
        ),
        {(0, 1), (1, 2)},
      );
      // It is as long as a line would be, and not as what goes round it.
      expect(partners(_lines('M4 7v10h1v-10z'), _lines('M10 2v20M11 7v10')), {
        (0, 1),
      });
      // But anything wider than that is a ring, and that no line.
      expect(
        partners(_lines('M6 8v8'), _lines('${circle(9, 12, 2.55)}M11.5 8v8')),
        {(0, 1)},
      );
    });

    test('are only traded for the like of them', () {
      // Three bars for two: the middle one goes.
      final bars = _lines('M4 6h16M4 12h16M4 18h16');
      final cross = _lines('M6 6l12 12M18 6l-12 12');
      expect(partners(bars, cross).map((p) => p.$1).toSet(), {0, 2});
      expect(partners(cross, bars).map((p) => p.$2).toSet(), {0, 2});
      // An upright line stays one, though a level one would keep the balance better.
      final upright = _lines('M2 2v8'), either = _lines('M8 2v2M8 6h6');
      expect(partners(upright, either), {(0, 0)});
      expect(partners(either, upright), {(0, 0)});
      // And nothing goes a long way for it: a plus is not put together out of half of
      // another one and the minus across from that.
      final both = _lines('M7 9h4M9 7v4M13 16h4M4 4h16v16h-16zM4 20L20 4');
      final one = _lines('M3 12h6M6 9v6M18 19v-14l-4 4');
      expect(partners(both, one), containsAll([(0, 0), (1, 1)]));
      expect(partners(one, both), containsAll([(0, 0), (1, 1)]));
    });

    test('are found for what cannot be measured, too', () {
      final cost = [
        for (final row in const [
          [double.nan, 1.0, double.infinity],
          [2.0, double.nan, 3.0],
        ])
          Float64List.fromList(row),
      ];
      expect(PieceMatcher.assign(cost), [1, 0]);
    });
  });

  group('two parts are the same', () {
    IconPiece line(String attributes, [String d = 'M4 6h12l4 8']) =>
        _read(
          'fill="none" stroke="red" stroke-width="2" $attributes',
          '<path d="$d"/>',
        ).single;
    final plain = line('');

    test('to the last digit, or as good as', () {
      expect(Likeness.of(plain, line(''), 0.25), Likeness.same);
      expect(
        Likeness.of(plain, line('', 'M4 6.1h12l4 8'), 0.25),
        Likeness.near,
      );
      expect(
        Likeness.of(plain, line('', 'M4 6.4h12l4 8'), 0.25),
        Likeness.none,
      );
      expect(Likeness.of(plain, line('', 'M20 14l-4-8h-12'), 0), Likeness.same);
      expect(Likeness.of(plain, line('', 'M4 6h12l4 8z'), 0.25), Likeness.none);
    });

    test('only if they are drawn with the same pen', () {
      for (final other in const [
        'stroke-linecap="round"',
        'stroke-linejoin="bevel"',
        'opacity=".5"',
        'fill="red"',
      ]) {
        expect(Likeness.of(plain, line(other), 0.25), Likeness.none);
      }
      final two = _read(
        'fill="none" stroke="red" stroke-width="2"',
        '<path d="M4 6h12l4 8"/><path stroke-width="3" d="M4 6h12l4 8"/>',
      );
      expect(Likeness.of(two[0], two[1], 0.25), Likeness.none);
    });

    test('and all of their holes are', () {
      final [a] = _solids(['M2 2h20v20h-20zM5 5h4v4h-4zM15 15h4v4h-4z']);
      final [b] = _solids(['M2 2h20v20h-20zM15 15h4v4h-4zM5 5h4v4h-4z']);
      final [c] = _solids(['M2 2h20v20h-20zM5 5h4v4h-4zM5 15h4v4h-4z']);
      expect(Likeness.of(a, b, 0.25), Likeness.same);
      expect(Likeness.of(a, c, 0.25), Likeness.none);
    });
  });

  test('a piece that is moved is the same piece elsewhere', () {
    final [piece] = _solids(['M2 2h10v10h-10zM4 4a3 3 0 0 1 6 0z']);
    final moved = piece.moved(const Offset(3, -1));
    expect(moved.length, closeTo(piece.length, 1e-9));
    expect(moved.bounds.topLeft - piece.bounds.topLeft, const Offset(3, -1));
    expect(moved.ink, piece.ink);
    expect(moved.shape, piece.shape);
    expect(
      Likeness.of(
        piece,
        pieceOf([
          for (final c in moved.contours)
            contourAlong(c.curve.moved(const Offset(-3, 1))),
        ], piece.ink),
        0,
      ),
      Likeness.same,
    );
    expect(
      Polybezier.through(const [
        Offset.zero,
        Offset(3, 4),
      ]).moved(const Offset(1, 2)).pointAt(5),
      const Offset(4, 6),
    );
  });
}
