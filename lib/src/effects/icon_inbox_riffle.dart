import 'package:flutter/widgets.dart';

import '../easing.dart';
import '../icon_contour.dart';
import '../icon_effect.dart';
import '../icon_geometry.dart';
import '../motion.dart';

/// A two-sheet **riffle** for a stacked glyph such as an inbox: the back sheet
/// slips out, the front one follows and comes straight back, and the back one
/// returns last.
///
/// Every moving sheet passes *behind* whatever sits in front of it: the part a
/// nearer sheet or the tray would cover is masked away, which is the depth an
/// outline glyph cannot otherwise show.
///
/// Depth is read from the icon. Ranked from the top down, the first piece is
/// the back sheet, and the last [holdTray] are the tray, which stays put.
class IconInboxRiffle extends IconEffect with IconEffectEquality {
  /// Riffles once over [duration].
  const IconInboxRiffle({
    this.duration = IconMotion.iconPress,
    this.drop = 6,
    this.rise = 7,
    this.holdTray = 1,
    this.backOutEnd = 0.30,
    this.frontOutStart = 0.22,
    this.frontOutEnd = 0.52,
    this.frontInEnd = 0.80,
    this.backInStart = 0.72,
  });

  @override
  final Duration duration;

  /// How far a sheet sinks as it leaves, in viewBox units.
  final double drop;

  /// How far below its slot a sheet starts on its way back up. Negative brings
  /// it down from above instead.
  final double rise;

  /// How many of the lowest pieces are the tray.
  final int holdTray;

  /// The back sheet leaves between 0 and here.
  final double backOutEnd;

  /// The front sheet starts to leave here.
  final double frontOutStart;

  /// The front sheet is gone here, and turns straight round.
  final double frontOutEnd;

  /// The front sheet is back here.
  final double frontInEnd;

  /// The back sheet starts back here, and is home at 1.
  final double backInStart;

  @override
  List<Object?> get props => <Object?>[
    duration,
    drop,
    rise,
    holdTray,
    backOutEnd,
    frontOutStart,
    frontOutEnd,
    frontInEnd,
    backInStart,
  ];

  @override
  void paint(
    Canvas canvas,
    Size size,
    IconGeometry geom,
    double t,
    Paint paint,
  ) {
    if (t <= 0 || t >= 1) return geom.paint(canvas, paint);
    final sheets = geom.piecesTopDown;
    final n = sheets.length;
    final tray = (n - holdTray).clamp(0, n);
    final reach = paint.strokeWidth;
    final cover = _covers[geom] ??= _coversOf(sheets, geom.strokeWidth);

    for (var i = 0; i < n; i++) {
      final (dy, alpha) = _pose(i, tray, t);
      if (alpha <= 0) continue;
      final moving = sheets[i].bounds.shift(Offset(0, dy)).inflate(reach);
      canvas.save();
      for (final j in cover[i]) {
        final (fy, shown) = _pose(j, tray, t);
        if (shown <= 0) continue; // a sheet that has gone hides nothing
        if (dy == 0 && fy == 0) continue; // nor does one where both belong
        if (!sheets[j].bounds.shift(Offset(0, fy)).overlaps(moving)) continue;
        canvas.translate(0, fy);
        canvas.clipPath(_outside[sheets[j]] ??= _everythingBut(sheets[j]));
        canvas.translate(0, -fy);
      }
      canvas.translate(0, dy);
      sheets[i].paint(canvas, paint, alpha: alpha);
      canvas.restore();
    }
  }

  /// Offset and opacity of the piece ranked [rank] at time [t].
  (double, double) _pose(int rank, int tray, double t) {
    if (rank >= tray) return (0, 1);
    if (rank == 0) {
      if (t < backOutEnd) return _leaving(t / backOutEnd);
      if (t < backInStart) return (0, 0);
      return _returning((t - backInStart) / (1 - backInStart));
    }
    if (t <= frontOutStart || t >= frontInEnd) return (0, 1);
    if (t < frontOutEnd) {
      return _leaving((t - frontOutStart) / (frontOutEnd - frontOutStart));
    }
    return _returning((t - frontOutEnd) / (frontInEnd - frontOutEnd));
  }

  (double, double) _leaving(double local) {
    // Moves at once and then slows: easing in here would feel like lag.
    final e = IconicEase.arrive.at(local.clamp(0.0, 1.0));
    return (drop * e, 1 - e);
  }

  (double, double) _returning(double local) {
    final e = IconicEase.arrive.at(local.clamp(0.0, 1.0));
    return (rise * (1 - e), e);
  }

  /// For each piece of an icon, which of the nearer ones hide it as it passes
  /// behind them.
  ///
  /// Not one it already lies over at rest. Whatever the two are, the icon shows
  /// them together, and hiding either would take part of it away.
  static final Expando<List<List<int>>> _covers = Expando<List<List<int>>>(
    'IconInboxRiffle',
  );

  static List<List<int>> _coversOf(List<IconPiece> sheets, double lineWidth) {
    // Both edges of a line are looked at: it may run along that of the other.
    const probes = 32;
    bool hides(IconPiece near, IconPiece far) {
      if (!near.bounds.inflate(lineWidth).overlaps(far.bounds)) return true;
      final reach = far.ink.stroke ? 0.45 * lineWidth * far.ink.weight : 0.0;
      var over = 0;
      for (final c in far.contours) {
        for (var i = 0; i < probes; i++) {
          final at = c.length * (i + 0.5) / probes;
          final p = c.pointAt(at), way = c.tangentAt(at) * reach;
          for (final side in const <double>[-1, 1]) {
            final x = p.dx - way.dy * side, y = p.dy + way.dx * side;
            var inside = 0;
            for (final edge in _edgesOf(near)) {
              if (edge.curve.encloses(x, y)) inside++;
            }
            if (inside.isOdd) over++;
          }
        }
      }
      // The end of a line may well rest on the edge of the tray.
      return over <= 0.05 * 2 * probes * far.contours.length;
    }

    return <List<int>>[
      for (var i = 0; i < sheets.length; i++)
        <int>[
          for (var j = i + 1; j < sheets.length; j++)
            if (hides(sheets[j], sheets[i])) j,
        ],
    ];
  }

  /// What a sheet reaches to: a line all the way round it, and a solid as far as
  /// there is any of it. There is no looking through the one, but there is
  /// through a hole in the other.
  static List<IconContour> _edgesOf(IconPiece sheet) =>
      sheet.ink.fill ? sheet.contours : <IconContour>[sheet.outline];

  /// For each piece, a mask of everything around it. Clipping to one per nearer
  /// sheet leaves exactly what none of them covers, with no path arithmetic on
  /// the way.
  ///
  /// It reaches just past the icon's box and no further: a mask costs the
  /// rasterizer by its area.
  static final Expando<Path> _outside = Expando<Path>('IconInboxRiffle');

  static Path _everythingBut(IconPiece piece) {
    final silhouette = Path();
    for (final edge in _edgesOf(piece)) {
      edge.curve.appendTo(silhouette);
      if (!edge.isClosed) silhouette.close();
    }
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(
        const Rect.fromLTWH(
          0,
          0,
          IconGeometry.grid,
          IconGeometry.grid,
        ).expandToInclude(piece.bounds).inflate(IconGeometry.grid / 2),
      )
      ..addPath(silhouette, Offset.zero);
  }
}
