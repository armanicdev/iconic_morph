import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/iconic_morph.dart';

// Without a binding: a controller is as good a thing as any to test an app's logic
// with, and there are no frames in such a test.
void main() {
  test('a controller counts its commands and tells the last', () {
    final remote = IconicAnimatedIconController();
    final heard = <(int, bool)>[];
    remote
      ..addListener(() => heard.add((remote.epoch, remote.stopRequested)))
      ..play()
      ..stop()
      ..play();
    expect(heard, [(1, false), (2, true), (3, false)]);
    remote.dispose();
  });
}
