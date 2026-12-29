// Material is moving out into a package of its own, which the oldest Flutter this
// one supports has never heard of.
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart' hide Icons;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

import 'support/render.dart';

const Color red = Color(0xFFE53935);
const Color blue = Color(0xFF1E88E5);

/// Each widget of the package, given neither colour nor size.
const Map<String, Widget> widgets = <String, Widget>{
  'IconImage': IconImage.svg(Icons.menu),
  'IconicAnimatedIcon': IconicAnimatedIcon(Icons.menu, effect: IconSpin3D()),
  'IconicBlurSwap': IconicBlurSwap(Icons.menu),
  'IconicMorph': IconicMorph(Icons.menu, Icons.close),
  'IconicMorphHero': IconicMorphHero(Icons.menu),
  'IconicMorphSequence': IconicMorphSequence([Icons.menu]),
  'IconicShapeMorph': IconicShapeMorph(Icons.menu, Icons.close),
};

/// The colour the one icon on screen is painted.
Color colorOf(WidgetTester tester, Finder icon) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(of: icon, matching: find.byType(CustomPaint)),
  );
  return (paint.painter! as dynamic).color as Color;
}

Widget themed(Color? color, Widget child, {double? size, double? opacity}) =>
    IconTheme(
      data: IconThemeData(color: color, size: size, opacity: opacity),
      child: child,
    );

Widget worded(Color color, Widget child) =>
    DefaultTextStyle(style: TextStyle(color: color), child: child);

void main() {
  tearDown(IconGeometry.evict);

  Widget host(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: child),
  );

  widgets.forEach((name, widget) {
    testWidgets('$name takes its size and colour from what is around it', (
      tester,
    ) async {
      final icon = find.byWidget(widget);
      await tester.pumpWidget(host(widget));
      expect(tester.getSize(icon), const Size.square(24));
      expect(colorOf(tester, icon), black);

      await tester.pumpWidget(host(worded(blue, widget)));
      expect(colorOf(tester, icon), blue);

      // Whichever is closer speaks for it.
      await tester.pumpWidget(
        host(worded(blue, themed(red, size: 40, widget))),
      );
      expect(tester.getSize(icon), const Size.square(40));
      expect(colorOf(tester, icon), red);
      await tester.pumpWidget(
        host(themed(red, size: 40, worded(blue, widget))),
      );
      expect(tester.getSize(icon), const Size.square(40));
      expect(colorOf(tester, icon), blue);

      // It follows when they change.
      await tester.pumpWidget(host(themed(red, size: 40, worded(red, widget))));
      expect(colorOf(tester, icon), red);
    });
  });

  testWidgets('a theme with no colour leaves it to the text', (tester) async {
    final widget = widgets.values.first;
    await tester.pumpWidget(host(worded(blue, themed(null, size: 40, widget))));
    expect(colorOf(tester, find.byWidget(widget)), blue);
  });

  testWidgets('a faded theme fades it', (tester) async {
    final widget = widgets.values.first;
    await tester.pumpWidget(host(themed(red, opacity: 0.5, widget)));
    final color = colorOf(tester, find.byWidget(widget));
    expect(color.a, closeTo(0.5, 1e-6));
    expect(color.withValues(alpha: 1), red);
  });

  // The point of it all: put one where an Icon would go, and it looks the part.
  final places = <String, Widget Function(Widget icon)>{
    'an IconButton': (i) => IconButton(onPressed: () {}, icon: i),
    'an IconButton that is off': (i) => IconButton(onPressed: null, icon: i),
    'an IconButton with a colour and size of its own':
        (i) => IconButton(onPressed: () {}, color: red, iconSize: 32, icon: i),
    'a filled IconButton': (i) => IconButton.filled(onPressed: () {}, icon: i),
    'a FilledButton':
        (i) => FilledButton.icon(
          onPressed: () {},
          icon: i,
          label: const Text('Go'),
        ),
    'a FloatingActionButton':
        (i) => FloatingActionButton(onPressed: () {}, child: i),
    'an AppBar': (i) => AppBar(leading: i),
    'a ListTile': (i) => ListTile(leading: i, title: const Text('Row')),
    'a NavigationBar':
        (i) => NavigationBar(
          destinations: [
            NavigationDestination(icon: i, label: 'One'),
            const NavigationDestination(icon: SizedBox(), label: 'Two'),
          ],
        ),
    'a TabBar': (i) => TabBar(tabs: [Tab(icon: i)]),
    'a Chip': (i) => Chip(avatar: i, label: const Text('Chip')),
  };
  places.forEach((name, place) {
    testWidgets('in $name it looks as an Icon would', (tester) async {
      Widget app(Widget icon) => MaterialApp(
        home: DefaultTabController(
          length: 1,
          child: Scaffold(body: Center(child: place(icon))),
        ),
      );
      await tester.pumpWidget(app(const Icon(IconData(0x41))));
      final glyph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.byType(Icon), matching: find.byType(RichText)),
      );
      final style = glyph.text.style!;

      await tester.pumpWidget(app(const IconicMorphHero(Icons.menu)));
      await tester.pumpAndSettle();
      final icon = find.byType(IconicMorphHero);
      expect(colorOf(tester, icon), style.color, reason: 'colour');
      expect(
        tester
            .widget<CustomPaint>(
              find.descendant(of: icon, matching: find.byType(CustomPaint)),
            )
            .size,
        Size.square(style.fontSize!),
        reason: 'size',
      );
    });
  });
}
