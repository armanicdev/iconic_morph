// Internal: not exported, so documented where it helps rather than throughout.
// ignore_for_file: public_member_api_docs

import '../icon_geometry.dart';

/// Morphs that have been worked out, each kept for as long as the icon it sets
/// out from is.
///
/// A list of a hundred like buttons has one morph between them, and a loop through
/// four icons has four, however often it goes round.
final class MorphCache<How, Morph extends Object> {
  /// How many to keep that set out from the same icon. After that, each new one
  /// takes the place of the oldest.
  static const int _most = 16;

  final Expando<Map<(IconGeometry, How), Morph>> _from =
      Expando<Map<(IconGeometry, How), Morph>>();

  /// The morph from [from] to [to] made as [how] says, by [work] if it is new.
  Morph find(
    IconGeometry from,
    IconGeometry to,
    How how,
    Morph Function() work,
  ) {
    final known = _from[from] ??= <(IconGeometry, How), Morph>{};
    final key = (to, how);
    if (known[key] case final morph?) return morph;
    final morph = work();
    if (known.length >= _most) known.remove(known.keys.first);
    return known[key] = morph;
  }
}
