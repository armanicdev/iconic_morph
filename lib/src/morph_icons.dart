/// Three icons that come with the package, so an example runs before you have
/// any of your own.
///
/// ```dart
/// IconicMorph(MorphIcons.user, MorphIcons.face)
/// ```
abstract final class MorphIcons {
  static const String _base = 'packages/iconic_morph/assets/icons';

  /// A person.
  static const String user = '$_base/user-01.svg';

  /// A face in a frame.
  static const String face = '$_base/face-id.svg';

  /// A padlock.
  static const String lock = '$_base/lock-01.svg';

  /// All three, in the order they tell a story.
  static const List<String> chain = <String>[user, face, lock];
}
