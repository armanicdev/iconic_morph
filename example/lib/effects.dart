import 'package:flutter/widgets.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'icons.dart';

/// An icon, and something for it to do.
typedef Demo = ({String name, String icon, IconEffect effect, Color? color});

/// The blue the examples use for emphasis.
const Color accent = Color(0xFF6AA2FF);

/// The red of a heart that means it.
const Color rose = Color(0xFFFF5A79);

/// One of everything a single icon can do.
const List<Demo> demos = <Demo>[
  (
    name: 'Spin',
    icon: MorphIcons.lock,
    effect: IconSpin3D.unlock(),
    color: null,
  ),
  (
    name: 'Flip in',
    icon: DemoIcons.gear,
    effect: IconSpin3D.flipIn(),
    color: null,
  ),
  (name: 'Draw', icon: DemoIcons.shield, effect: IconTrimDraw(), color: null),
  (
    name: 'Bloom',
    icon: MorphIcons.face,
    effect: IconTrimDraw(continuous: false),
    color: null,
  ),
  (name: 'Trace', icon: DemoIcons.shield, effect: IconTrace(), color: accent),
  (
    name: 'Sequence',
    icon: DemoIcons.bell,
    effect: IconSequence(<IconStep>[
      IconStep(IconTrimDraw(), start: 0, end: 0.6),
      IconStep(IconSpin3D(), start: 0.6, end: 1),
    ], duration: Duration(milliseconds: 1500)),
    color: null,
  ),
  (name: 'Converge', icon: DemoIcons.grid, effect: IconConverge(), color: null),
  (name: 'Grid pop', icon: DemoIcons.grid, effect: IconGridPop(), color: null),
  (
    name: 'Detail spin',
    icon: DemoIcons.home,
    effect: IconDetailSpin(),
    color: null,
  ),
  (
    name: 'Line shrink',
    icon: DemoIcons.menu,
    effect: IconLineShrink(),
    color: null,
  ),
  (name: 'Shuffle', icon: DemoIcons.card, effect: IconShuffle(), color: null),
  (
    name: 'Riffle',
    icon: DemoIcons.inbox,
    effect: IconInboxRiffle(drop: 5, rise: 5),
    color: null,
  ),
  (
    name: 'Lock engage',
    icon: MorphIcons.lock,
    effect: IconLockEngage(),
    color: null,
  ),
  (
    name: 'Weight pulse',
    icon: DemoIcons.heart,
    effect: IconWeightPulse(),
    color: null,
  ),
  (
    name: 'Breathe',
    icon: DemoIcons.heartSolid,
    effect: IconBreathe(amplitude: 0.1),
    color: rose,
  ),
  (name: 'Blink', icon: MorphIcons.face, effect: IconBlink(), color: null),
  (
    name: 'Idle tilt',
    icon: DemoIcons.card,
    effect: IconSpin3D.idleTilt(tilt: 0.5),
    color: null,
  ),
  (
    name: 'Idle trace',
    icon: MorphIcons.user,
    effect: IconTrace.idle(duration: Duration(seconds: 3)),
    color: accent,
  ),
];
