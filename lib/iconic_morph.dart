/// Path-level icon animation for Flutter: morph one SVG icon into another, spin
/// it in 3D at a constant stroke, draw it on, or keep it quietly alive, all from
/// the SVGs you already have and with no dependencies.
///
/// ```dart
/// import 'package:iconic_morph/iconic_morph.dart';
///
/// // An icon that follows your state:
/// IconicMorphHero(isOpen ? 'assets/close.svg' : 'assets/menu.svg');
///
/// // One icon, animated:
/// IconicAnimatedIcon('assets/lock.svg', effect: const IconSpin3D.unlock());
///
/// // An outline that fills in, and empties again:
/// IconicShapeMorph.toggle(
///   off: 'assets/heart.svg',
///   on: 'assets/heart_solid.svg',
///   isOn: liked,
/// );
/// ```
///
/// Everywhere an icon is asked for, give the path of an SVG asset or SVG markup
/// itself.
library;

export 'src/animated_icon.dart' show IconicAnimatedIcon;
export 'src/blur_swap.dart' show BlurSwapFrame, BlurSwapPose, IconicBlurSwap;
export 'src/easing.dart' show IconicEase, IconicSpringCurve;
export 'src/effects/icon_blink.dart' show IconBlink;
export 'src/effects/icon_breathe.dart' show IconBreathe;
export 'src/effects/icon_converge.dart' show IconConverge;
export 'src/effects/icon_detail_spin.dart' show IconDetailSpin;
export 'src/effects/icon_grid_pop.dart' show IconGridPop;
export 'src/effects/icon_inbox_riffle.dart' show IconInboxRiffle;
export 'src/effects/icon_line_shrink.dart' show IconLineShrink;
export 'src/effects/icon_lock_engage.dart' show IconLockEngage;
export 'src/effects/icon_shuffle.dart' show IconShuffle;
export 'src/effects/icon_spin3d.dart' show IconSpin3D;
export 'src/effects/icon_trace.dart' show IconTrace;
export 'src/effects/icon_trim_draw.dart' show IconTrimDraw;
export 'src/effects/icon_weight_pulse.dart' show IconWeightPulse;
export 'src/icon_animation_profile.dart'
    show IconAnimationProfile, IconAnimations;
export 'src/icon_contour.dart' show IconContour, IconPiece;
export 'src/icon_controller.dart' show IconicAnimatedIconController;
export 'src/icon_effect.dart'
    show
        IconEffect,
        IconEffectEquality,
        IconEffectPainter,
        IconSequence,
        IconStep,
        appendContourRange,
        appendContourUpTo,
        kIconStrokeWidth,
        tintStroke;
export 'src/icon_geometry.dart' show IconGeometry, IconGeometryResolver;
export 'src/icon_image.dart' show IconImage;
export 'src/morph/icon_morph.dart' show IconicMorph, IconicMorphPainter;
export 'src/morph/morph_geometry.dart' show MorphGeometry;
export 'src/morph/morph_hero.dart' show IconicMorphHero;
export 'src/morph/morph_plan.dart' show IconMorphPlan, MorphAssemble, MorphExit;
export 'src/morph/morph_sequence.dart' show IconicMorphSequence;
export 'src/morph/path_morph.dart' show PathMorph;
export 'src/morph/shape_morph.dart'
    show
        IconicShapeMorph,
        ShapeMorphGap,
        ShapeMorphGeometry,
        ShapeMorphPainter,
        ShapeMorphPair,
        ShapeMorphSpec;
export 'src/morph_icons.dart' show MorphIcons;
export 'src/motion.dart' show IconMotion;
export 'src/projection_3d.dart' show Projector3D, Spin3DAxis;
export 'src/stroke_taper.dart' show StrokeTaper;
