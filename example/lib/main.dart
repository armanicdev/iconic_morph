import 'package:flutter/widgets.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'icons.dart';

/// A gallery of everything `iconic_morph` does. No Material, no assets of its
/// own: the icons are SVG markup in `icons.dart`, plus the three that come with
/// the package.
void main() {
  // How an icon behaves wherever it appears, said once.
  IconAnimations.registerAll(<String, IconAnimationProfile>{
    MorphIcons.user: const IconAnimationProfile(intro: IconTrimDraw()),
    MorphIcons.face: const IconAnimationProfile(
      idle: IconBlink(),
      morphInto: IconMorphPlan(heroAnchor: Offset(12, 16)), // the smile
    ),
    MorphIcons.lock: const IconAnimationProfile(idle: IconSpin3D.idleTilt()),
  });
  runApp(const GalleryApp());
}

const Color _ink = Color(0xFFE9EDF2);
const Color _quiet = Color(0xFF8A93A0);
const Color _paper = Color(0xFF0E1116);
const Color _card = Color(0xFF161B22);
const Color _edge = Color(0xFF232B36);
const Color _accent = Color(0xFF6AA2FF);

/// The gallery.
class GalleryApp extends StatelessWidget {
  /// Shows the gallery.
  const GalleryApp({super.key});

  @override
  Widget build(BuildContext context) => WidgetsApp(
    title: 'iconic_morph',
    color: _accent,
    debugShowCheckedModeBanner: false,
    builder:
        (context, _) => const ColoredBox(
          color: _paper,
          // Icons take the colour of the text around them unless told otherwise.
          child: DefaultTextStyle(
            style: TextStyle(color: _ink, fontSize: 13, height: 1.35),
            child: SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 36),
                child: Center(
                  child: SizedBox(
                    width: 720,
                    child: Column(
                      children: <Widget>[
                        _Header(),
                        _Section(
                          'They follow your state',
                          'Tap one. Tap again half way and it turns round in mid-air.',
                          _Toggles(),
                        ),
                        _Section(
                          'One line travels',
                          'Drag along the timeline.',
                          _Timeline(),
                        ),
                        _Section(
                          'One icon, animated',
                          'Tap to replay.',
                          _Effects(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
  );
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) => const Column(
    children: <Widget>[
      IconicMorphSequence(MorphIcons.chain, size: 112),
      SizedBox(height: 20),
      Text('iconic_morph', style: TextStyle(fontSize: 30)),
      SizedBox(height: 4),
      Text(
        'your SVG icons, moving · no dependencies',
        style: TextStyle(color: _quiet),
      ),
    ],
  );
}

// ── toggles ─────────────────────────────────────────────────────────────────

class _Toggles extends StatelessWidget {
  const _Toggles();

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 12,
    runSpacing: 12,
    children: <Widget>[
      // Two states of one thing: what they share holds still, the rest bends.
      _Toggle(
        'Menu',
        (on) => IconicShapeMorph.toggle(
          off: DemoIcons.menu,
          on: DemoIcons.close,
          isOn: on,
          size: 48,
        ),
      ),
      _Toggle(
        'Like',
        (on) => IconicShapeMorph.toggle(
          off: DemoIcons.heart,
          on: DemoIcons.heartSolid,
          isOn: on,
          size: 48,
          colorEnd: const Color(0xFFFF5A79),
        ),
      ),
      _Toggle(
        'Mute',
        (on) => IconicShapeMorph.toggle(
          off: DemoIcons.bell,
          on: DemoIcons.bellOff,
          isOn: on,
          size: 48,
        ),
      ),
      _Toggle(
        'Play',
        (on) => IconicShapeMorph.toggle(
          off: DemoIcons.play,
          on: DemoIcons.pause,
          isOn: on,
          size: 48,
        ),
      ),
      // Any number of states: hand the hero another icon.
      _Toggle(
        'Theme',
        (on) => IconicMorphHero(on ? DemoIcons.moon : DemoIcons.sun, size: 48),
      ),
      // Nothing in common: swap them through a blur.
      _Toggle(
        'Copy',
        (on) => IconicBlurSwap(on ? DemoIcons.check : DemoIcons.copy, size: 48),
      ),
    ],
  );
}

class _Toggle extends StatefulWidget {
  const _Toggle(this.label, this.icon);

  final String label;
  final Widget Function(bool on) icon;

  @override
  State<_Toggle> createState() => _ToggleState();
}

class _ToggleState extends State<_Toggle> {
  bool _on = false;

  @override
  Widget build(BuildContext context) => _Tile(
    label: widget.label,
    onTap: () => setState(() => _on = !_on),
    child: widget.icon(_on),
  );
}

// ── timeline ────────────────────────────────────────────────────────────────

class _Timeline extends StatefulWidget {
  const _Timeline();

  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  double _at = 0.3;

  @override
  Widget build(BuildContext context) => _Panel(
    child: Column(
      children: <Widget>[
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 40,
          runSpacing: 24,
          children: <Widget>[
            // `scrub` holds the frame: for a slider, a scroll or a drag.
            IconicMorph(MorphIcons.user, MorphIcons.face, size: 96, scrub: _at),
            IconicMorph(MorphIcons.face, MorphIcons.lock, size: 96, scrub: _at),
            IconicMorph(
              DemoIcons.shield,
              DemoIcons.check,
              size: 96,
              scrub: _at,
            ),
            IconicMorph(DemoIcons.gear, DemoIcons.home, size: 96, scrub: _at),
          ],
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, box) {
            void to(double x) =>
                setState(() => _at = (x / box.maxWidth).clamp(0.0, 1.0));
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => to(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => to(d.localPosition.dx),
              child: SizedBox(
                height: 32,
                child: Align(
                  alignment: Alignment(_at * 2 - 1, 0),
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: const BoxDecoration(
                      color: _accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        Container(height: 2, color: _edge),
      ],
    ),
  );
}

// ── effects ─────────────────────────────────────────────────────────────────

class _Effects extends StatelessWidget {
  const _Effects();

  static const List<(String, String, IconEffect)> _all =
      <(String, String, IconEffect)>[
        ('Spin 3D', MorphIcons.lock, IconSpin3D.unlock()),
        ('Flip in', DemoIcons.gear, IconSpin3D.flipIn()),
        ('Draw', DemoIcons.shield, IconTrimDraw()),
        ('Bloom', MorphIcons.face, IconTrimDraw(continuous: false)),
        ('Converge', DemoIcons.grid, IconConverge()),
        ('Weight pulse', DemoIcons.heart, IconWeightPulse()),
        ('Detail spin', DemoIcons.home, IconDetailSpin()),
        ('Grid pop', DemoIcons.grid, IconGridPop()),
        ('Line shrink', DemoIcons.menu, IconLineShrink()),
        ('Shuffle', DemoIcons.card, IconShuffle()),
        ('Riffle', DemoIcons.inbox, IconInboxRiffle(drop: 5, rise: 5)),
        ('Lock engage', MorphIcons.lock, IconLockEngage()),
        ('Blink', MorphIcons.face, IconBlink()),
        ('Breathe', DemoIcons.heartSolid, IconBreathe()),
        ('Idle tilt', DemoIcons.card, IconSpin3D.idleTilt()),
        (
          'Sequence',
          DemoIcons.bell,
          IconSequence(<IconStep>[
            IconStep(IconTrimDraw(), start: 0, end: 0.6),
            IconStep(IconSpin3D(), start: 0.6, end: 1),
          ], duration: Duration(milliseconds: 1500)),
        ),
      ];

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 12,
    runSpacing: 12,
    children: <Widget>[
      for (final (label, icon, effect) in _all) _Effect(label, icon, effect),
      const _Effect('Trace', DemoIcons.shield, IconTrace(), color: _accent),
    ],
  );
}

class _Effect extends StatefulWidget {
  const _Effect(this.label, this.icon, this.effect, {this.color});

  final String label;
  final String icon;
  final IconEffect effect;
  final Color? color;

  @override
  State<_Effect> createState() => _EffectState();
}

class _EffectState extends State<_Effect> {
  final IconicAnimatedIconController _remote = IconicAnimatedIconController();

  @override
  void dispose() {
    _remote.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Tile(
    label: widget.label,
    onTap: _remote.play,
    child: IconicAnimatedIcon(
      widget.icon,
      effect: widget.effect,
      controller: _remote,
      size: 48,
      color: widget.color,
    ),
  );
}

// ── furniture ───────────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  const _Section(this.title, this.hint, this.child);

  final String title;
  final String hint;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 52),
    child: Column(
      children: <Widget>[
        Text(title, style: const TextStyle(fontSize: 19)),
        const SizedBox(height: 4),
        Text(
          hint,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _quiet),
        ),
        const SizedBox(height: 20),
        child,
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = 24});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _edge),
    ),
    child: Padding(padding: EdgeInsets.all(padding), child: child),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.onTap, required this.child});

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 108,
        child: _Panel(
          padding: 16,
          child: Column(
            children: <Widget>[
              child,
              const SizedBox(height: 12),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _quiet, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
