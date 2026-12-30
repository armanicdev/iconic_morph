/// @docImport 'animated_icon.dart';
/// @docImport 'morph/icon_morph.dart';
/// @docImport 'morph/morph_hero.dart';
/// @docImport 'morph/shape_morph.dart';
library;

import 'package:flutter/foundation.dart';

/// Plays an icon from outside it: from a tap, a list row coming into view, a
/// request that finished.
///
/// One controller works with [IconicAnimatedIcon], [IconicMorph],
/// [IconicShapeMorph] and [IconicMorphHero.actionController], and may be handed
/// to several of them to play them together. A command that arrives while an
/// icon is still loading is carried out once it has. One given in the same
/// handler as a `setState` goes for whatever that brings, be it a new icon or a
/// new effect.
///
/// ```dart
/// final icon = IconicAnimatedIconController();
/// …
/// GestureDetector(
///   onTap: icon.play,
///   child: IconicAnimatedIcon(
///     MorphIcons.lock,
///     effect: const IconSpin3D.unlock(),
///     controller: icon,
///     autoplay: false,
///   ),
/// )
/// ```
class IconicAnimatedIconController extends ChangeNotifier {
  /// A controller that has given no command yet.
  IconicAnimatedIconController();

  int _epoch = 0;
  bool _stopRequested = false;

  /// How many commands have been given.
  int get epoch => _epoch;

  /// Whether the last command was [stop].
  bool get stopRequested => _stopRequested;

  /// Plays from the beginning. Playing again mid-way starts over.
  void play() => _command(stop: false);

  /// Stops, and brings the icon back to how it looks at rest.
  void stop() => _command(stop: true);

  void _command({required bool stop}) {
    _stopRequested = stop;
    _epoch++;
    notifyListeners();
  }
}
