/// The icons of this example, as SVG markup: every widget in `iconic_morph`
/// takes that as readily as the path of an asset.
///
/// They are drawn the way icon sets really are, with primitives, fills,
/// groups and opacity as well as plain stroked paths.
abstract final class DemoIcons {
  static const String _line =
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" '
      'stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">';
  static const String _solid = '<svg viewBox="0 0 24 24" fill="currentColor">';

  static const String menu =
      '$_line<path d="M4 6.5h16M4 12h16M4 17.5h16"/></svg>';
  static const String close = '$_line<path d="M6 6l12 12M18 6L6 18"/></svg>';

  static const String play =
      '$_line<path d="M7 5.3v13.4a1 1 0 0 0 1.5.86l11.4-6.7a1 1 0 0 0 '
      '0-1.72L8.5 4.44A1 1 0 0 0 7 5.3Z"/></svg>';
  static const String pause =
      '$_line<rect x="6" y="4.5" width="4" height="15" rx="1"/>'
      '<rect x="14" y="4.5" width="4" height="15" rx="1"/></svg>';

  static const String heart =
      '$_line<path d="M12 20.25C5.5 14.75 3 11.75 3 8.4A4.9 4.9 0 0 1 12 '
      '5.9a4.9 4.9 0 0 1 9 2.5c0 3.35-2.5 6.35-9 11.85Z"/></svg>';
  static const String heartSolid =
      '$_solid<path d="M12 21.4C4.9 15.4 2.1 12.2 2.1 8.4A5.8 5.8 0 0 1 12 '
      '4.55 5.8 5.8 0 0 1 21.9 8.4c0 3.8-2.8 7-9.9 13Z"/></svg>';

  static const String bell =
      '$_line<path d="M5 17c1.4-1.5 2-3.2 2-7a5 5 0 0 1 10 0c0 3.8.6 5.5 2 7Z"/>'
      '<path d="M10.3 20.5h3.4"/></svg>';

  /// The same bell with room made for a slash.
  static const String bellOff =
      '$_line<path d="M14.2 17H5c1.4-1.5 2-3.2 2-7 0-.38.04-.75.12-1.11M9.93 '
      '5.45A5 5 0 0 1 17 10c0 .75.02 1.41.07 2.01M4 4l16 16"/>'
      '<path d="M10.3 20.5h3.4"/></svg>';

  static const String sun =
      '$_line<circle cx="12" cy="12" r="4"/><path d="M12 2.5v2M12 19.5v2M2.5 '
      '12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 '
      '6.7l1.4-1.4"/></svg>';
  static const String moon =
      '$_line<path d="M20.5 14.3A8.8 8.8 0 1 1 9.7 3.5a6.9 6.9 0 0 0 10.8 '
      '10.8Z"/></svg>';

  static const String copy =
      '$_line<rect x="9" y="9" width="11.5" height="11.5" rx="2.5"/>'
      '<path d="M5.5 15A2 2 0 0 1 3.5 13V5.5a2 2 0 0 1 2-2H13a2 2 0 0 1 2 2"/></svg>';
  static const String check = '$_line<path d="M5 12.5l4.7 4.7L19 7.5"/></svg>';

  static const String shield =
      '$_line<path d="M12 3l7.5 2.75v5.75c0 4.6-3 7.9-7.5 9.5-4.5-1.6-7.5-4.9-'
      '7.5-9.5V5.75Z"/><path d="M8.8 12l2.3 2.3 4.2-4.5"/></svg>';
  static const String home =
      '$_line<path d="M4 10.6L12 4l8 6.6V18a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2Z"/>'
      '<path d="M9 15c1.8 1.5 4.2 1.5 6 0"/></svg>';
  static const String inbox =
      '$_line<path d="M8 4h8"/><path d="M6 8h12"/><path d="M4 12h4l1.8 3h4.4L16 '
      '12h4v6a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2Z"/></svg>';
  static const String grid =
      '$_line<circle cx="7.25" cy="7.25" r="3.25"/><rect x="13.5" y="4" '
      'width="6.5" height="6.5" rx="1.5"/><rect x="4" y="13.5" width="6.5" '
      'height="6.5" rx="1.5"/><path d="M16.75 13.5V20M13.5 16.75H20"/></svg>';

  /// Two inks: a light body under a full-strength outline.
  static const String card =
      '<svg viewBox="0 0 24 24"><rect x="3" y="5.5" width="18" height="13" '
      'rx="2.5" fill="currentColor" opacity=".22"/><g fill="none" '
      'stroke="currentColor" stroke-width="1.75" stroke-linecap="round" '
      'stroke-linejoin="round"><rect x="3" y="5.5" width="18" height="13" '
      'rx="2.5"/><path d="M3 10h18M7 14.5h3"/></g></svg>';
  static const String gear =
      '$_solid<path fill-rule="evenodd" d="M10.2 2.5h3.6l.5 2.7 1.9 1.1 2.6-.9 '
      '1.8 3.1-2.1 1.8v2.4l2.1 1.8-1.8 3.1-2.6-.9-1.9 1.1-.5 2.7h-3.6l-.5-2.7-1.9'
      '-1.1-2.6.9-1.8-3.1 2.1-1.8v-2.4L3.4 8.5l1.8-3.1 2.6.9 1.9-1.1ZM12 8.5a3.5 '
      '3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7Z"/></svg>';
}
