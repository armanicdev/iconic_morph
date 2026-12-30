/// @docImport 'animated_icon.dart';
/// @docImport 'morph/icon_morph.dart';
/// @docImport 'morph/morph_hero.dart';
/// @docImport 'morph/shape_morph.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

/// Plays an icon from outside it: from a tap, a list row coming into view, a
/// request that finished.
///
/// One controller works with [IconicAnimatedIcon], [IconicMorph],
/// [IconicShapeMorph] and [IconicMorphHero.actionController], and may be handed
/// to several of them to play them together. A command that arrives while an
/// icon is still loading is carried out once it has. One given in the same
/// handler as a `setState` goes for whatever that brings, be it a new icon, a new
/// effect or the widget itself.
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
  bool _isFresh = false;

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
    if (_scheduler case final scheduler?) {
      _isFresh = true;
      scheduler
        ..addPostFrameCallback((_) => _isFresh = false)
        ..ensureVisualUpdate(); // or it would be fresh until there is one
    }
    notifyListeners();
  }

  /// What schedules frames, or null as long as there is no such thing: in `main`
  /// before `runApp`, or in a test of nothing but logic.
  static SchedulerBinding? get _scheduler {
    if (kDebugMode && BindingBase.debugBindingType() == null) return null;
    try {
      return SchedulerBinding.instance;
    } on Object {
      return null; // the only way to tell in a release build
    }
  }
}

/// For the widgets of this package. Not exported.
extension JustTold on IconicAnimatedIconController {
  /// What has been asked for since the last frame, true being to play and false to
  /// stop, or null if nothing has.
  ///
  /// It goes for whatever else is new about a widget by the next frame. Of
  /// `setState` and `play()` in one handler, a widget hears of the second first,
  /// and one that is only being put on screen does not hear of it at all.
  bool? get justTold => _isFresh ? !_stopRequested : null;
}
