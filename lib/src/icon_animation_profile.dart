/// @docImport 'morph/morph_hero.dart';
/// @docImport 'morph/morph_sequence.dart';
library;

import 'package:flutter/widgets.dart';

import 'icon_effect.dart';
import 'morph/morph_plan.dart';

/// How one icon behaves wherever it appears: how it makes its entrance, what it
/// does at rest, and how others morph into it.
///
/// Register it once with [IconAnimations] and [IconicMorphSequence] follows it.
@immutable
class IconAnimationProfile {
  /// A profile with the given behaviour.
  const IconAnimationProfile({
    this.intro,
    this.idle,
    this.morphInto = const IconMorphPlan(),
  });

  /// Played when the icon first appears, or null to simply be there.
  final IconEffect? intro;

  /// Played while it rests, or null to stay still.
  final IconEffect? idle;

  /// How other icons morph into this one.
  final IconMorphPlan morphInto;

  /// A copy with the given behaviour changed.
  IconAnimationProfile copyWith({
    IconEffect? intro,
    IconEffect? idle,
    IconMorphPlan? morphInto,
  }) => IconAnimationProfile(
    intro: intro ?? this.intro,
    idle: idle ?? this.idle,
    morphInto: morphInto ?? this.morphInto,
  );

  @override
  bool operator ==(Object other) =>
      other is IconAnimationProfile &&
      other.intro == intro &&
      other.idle == idle &&
      other.morphInto == morphInto;

  @override
  int get hashCode => Object.hash(intro, idle, morphInto);
}

/// Which icon behaves how, for the whole app.
///
/// ```dart
/// IconAnimations.registerAll({
///   MorphIcons.face: const IconAnimationProfile(
///     idle: IconBlink(),
///     morphInto: IconMorphPlan(heroAnchor: Offset(12, 16)),
///   ),
///   MorphIcons.lock: const IconAnimationProfile(intro: IconSpin3D.unlock()),
/// });
/// ```
///
/// [IconicMorphSequence] looks here. With [IconicMorphHero], pass on what you
/// need: `idleBuilder: IconAnimations.idleFor`.
abstract final class IconAnimations {
  static final Map<String, IconAnimationProfile> _profiles =
      <String, IconAnimationProfile>{};

  /// The behaviour of any icon that has none of its own.
  static IconAnimationProfile fallback = const IconAnimationProfile();

  /// Gives [icon] a [profile], replacing any it had.
  static void register(String icon, IconAnimationProfile profile) =>
      _profiles[icon] = profile;

  /// Gives many icons theirs at once, typically as the app starts.
  static void registerAll(Map<String, IconAnimationProfile> profiles) =>
      _profiles.addAll(profiles);

  /// Forgets every registration. Mostly for tests.
  static void reset() => _profiles.clear();

  /// Whether [icon] has a profile of its own.
  static bool has(String icon) => _profiles.containsKey(icon);

  /// The profile of [icon], or [fallback].
  static IconAnimationProfile of(String icon) => _profiles[icon] ?? fallback;

  /// What [icon] does at rest.
  static IconEffect? idleFor(String icon) => of(icon).idle;

  /// How [icon] first appears.
  static IconEffect? introFor(String icon) => of(icon).intro;

  /// How other icons morph into [icon].
  static IconMorphPlan planFor(String icon) => of(icon).morphInto;
}
