import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/svg.dart';

/// Writes what the reader emits back out, rounded, so a test reads like the SVG
/// it is about.
final class _Script extends SvgPathSink {
  final StringBuffer _out = StringBuffer();

  static String _n(double v) {
    final s = v.toStringAsFixed(3);
    final trimmed = s.replaceFirst(RegExp(r'\.?0+$'), '');
    return trimmed == '-0' ? '0' : trimmed;
  }

  void _add(String letter, List<double> v) {
    if (_out.isNotEmpty) _out.write(' ');
    _out.write('$letter${v.map(_n).join(',')}');
  }

  @override
  void moveTo(double x, double y) => _add('M', [x, y]);
  @override
  void lineTo(double x, double y) => _add('L', [x, y]);
  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => _add('C', [x1, y1, x2, y2, x3, y3]);
  @override
  void close() => _add('Z', const []);

  @override
  String toString() => '$_out';
}

String read(String? d) {
  final out = _Script();
  parseSvgPathData(d, out);
  return '$out';
}

void main() {
  group('commands', () {
    test('absolute and relative lines', () {
      expect(read('M1 2L3 4'), 'M1,2 L3,4');
      expect(read('m1 2l3 4'), 'M1,2 L4,6');
      expect(read('M1 2H5V6h-1v-1'), 'M1,2 L5,2 L5,6 L4,6 L4,5');
    });

    test('operands without a letter repeat the command', () {
      expect(read('M1 1L2 2 3 3 4 4'), 'M1,1 L2,2 L3,3 L4,4');
      expect(read('M1 1h1 1 1'), 'M1,1 L2,1 L3,1 L4,1');
    });

    test('a repeated moveto is a lineto', () {
      expect(read('M1 1 2 2 3 3'), 'M1,1 L2,2 L3,3');
      expect(read('m1 1 2 2 3 3'), 'M1,1 L3,3 L6,6');
    });

    test('a close returns to the start of the subpath', () {
      expect(read('M4 4h4v4zl1 1'), 'M4,4 L8,4 L8,8 Z L5,5');
      expect(read('M4 4h4v4zm1 1h1'), 'M4,4 L8,4 L8,8 Z M5,5 L6,5');
    });

    test('a smooth cubic reflects the last handle, or starts on the point', () {
      expect(
        read('M0 0C1 2 3 4 5 5S8 9 9 9'),
        'M0,0 C1,2,3,4,5,5 C7,6,8,9,9,9',
      );
      expect(read('M0 0S2 3 4 4'), 'M0,0 C0,0,2,3,4,4');
      expect(read('M0 0Q3 3 6 0S9 3 9 9'), endsWith('C6,0,9,3,9,9'));
    });

    test('a quadratic becomes the cubic that traces it', () {
      expect(read('M0 0Q3 6 6 0'), 'M0,0 C2,4,4,4,6,0');
      expect(read('M0 0q3 6 6 0t6 0'), 'M0,0 C2,4,4,4,6,0 C8,-4,10,-4,12,0');
      expect(read('M0 0T3 3'), 'M0,0 C0,0,1,1,3,3');
    });

    test('nothing in, nothing out', () {
      expect(read(null), '');
      expect(read(''), '');
      expect(read('  \n\t '), '');
    });
  });

  group('arcs', () {
    test('a half circle is two quarter turns, landing on the exact end', () {
      expect(
        read('M4 12A8 8 0 0 1 20 12'),
        'M4,12 C4,7.582,7.582,4,12,4 C16.418,4,20,7.582,20,12',
      );
    });

    test('flags choose the way round', () {
      expect(read('M4 12A8 8 0 0 0 20 12'), contains('12,20'));
      expect(read('M4 12A8 8 0 0 1 20 12'), contains('12,4'));
    });

    test('flags may run into the next operand', () {
      const spaced = 'M9 9a1 1 0 0 1 .5 .5';
      expect(read('M9 9a1 1 0 01.5.5'), read(spaced));
      expect(read('M9 9a1 1 0 0 1.5.5'), read(spaced));
    });

    test('radii too small to reach are scaled up', () {
      expect(read('M4 12A1 1 0 0 1 20 12'), read('M4 12A8 8 0 0 1 20 12'));
    });

    test('degenerate arcs are lines', () {
      expect(read('M1 1A0 5 0 0 1 9 9'), 'M1,1 L9,9');
      expect(read('M1 1A5 5 0 0 1 1 1'), 'M1,1 L1,1');
    });

    test('ends almost on top of each other stay finite', () {
      final out = read('M1 1A5 5 0 0 1 1 1.0000000000000002');
      expect(out, isNot(contains('NaN')));
      expect(out, isNot(contains('Infinity')));
    });

    test('rotation tilts the ellipse', () {
      expect(read('M0 0A4 2 90 0 1 4 0'), read('M0 0A2 4 0 0 1 4 0'));
    });
  });

  group('numbers', () {
    test('every way of running them together', () {
      expect(read('M1.5.5-1-2'), 'M1.5,0.5 L-1,-2');
      expect(read('M+1,-2 , 3 4'), 'M1,-2 L3,4');
      expect(read('M1e1 2E-1'), 'M10,0.2');
      expect(read('M5. 6.'), 'M5,6');
    });

    test('parse to the same double a literal would', () {
      double? got;
      parseSvgPathData('M0.1 0', _First((x) => got ??= x));
      expect(got, 0.1);
      got = null;
      parseSvgPathData('M12.345678 0', _First((x) => got ??= x));
      expect(got, 12.345678);
    });

    test('an exponent past the end of a double is an error, not infinity', () {
      expect(() => read('M1e999 0'), throwsFormatException);
      expect(read('M1e-999 0'), 'M0,0');
    });
  });

  group('malformed data', () {
    void fails(String d, int offset) {
      expect(
        () => read(d),
        throwsA(
          isA<FormatException>()
              .having((e) => e.offset, 'offset', offset)
              .having((e) => e.source, 'source', d),
        ),
        reason: d,
      );
    }

    test('says what is wrong and where', () {
      fails('L1 1', 0);
      fails('M1 1X2 2', 4);
      fails('M1 1L2', 6);
      fails('M1 1L2 z', 7);
      fails('M1 1a1 1 0 2 0 1 1', 11);
      fails('M1 1z2 2', 5);
      fails('M--1 2', 1);
    });

    test('everything before the error has been drawn', () {
      final out = _Script();
      expect(() => parseSvgPathData('M1 1L2 2L3', out), throwsFormatException);
      expect('$out', 'M1,1 L2,2');
    });
  });
}

final class _First extends SvgPathSink {
  _First(this._got);
  final void Function(double x) _got;
  @override
  void moveTo(double x, double y) => _got(x);
  @override
  void lineTo(double x, double y) {}
  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {}
  @override
  void close() {}
}
