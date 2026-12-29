import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';
import 'package:iconic_morph_example/main.dart' as example;

void main() {
  testWidgets('the gallery runs, and answers taps', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await IconGeometry.precache(MorphIcons.chain);
    example.main();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    for (final label in <String>[
      'Menu', 'Like', 'Mute', 'Play', 'Theme', 'Copy', 'Spin 3D', 'Riffle', //
    ]) {
      await tester.tap(find.text(label));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.text(label));
      await tester.pump(const Duration(milliseconds: 120));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
