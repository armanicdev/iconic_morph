import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iconic_morph/src/svg/svg_icon.dart';

import '../bin/bake.dart';
import 'support/render.dart';

void main() {
  late Directory folder;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('bake');
    File('${folder.path}/icons/menu.svg')
      ..createSync(recursive: true)
      ..writeAsStringSync(Icons.menu);
    File('${folder.path}/icons/more/duo.SVG')
      ..createSync(recursive: true)
      ..writeAsStringSync(Icons.duotone);
    File('${folder.path}/icons/notes.txt').writeAsStringSync('not an icon');
  });
  tearDown(() => folder.deleteSync(recursive: true));

  (int, String, String) run(List<String> args) {
    final out = StringBuffer(), err = StringBuffer();
    return (bake(args, out: out, err: err), '$out', '$err');
  }

  Map<String, Object?> manifest() =>
      json.decode(File('${folder.path}/out/icons.json').readAsStringSync())
          as Map<String, Object?>;

  test('writes one line per icon, keyed by path', () {
    final (code, out, err) = run([
      '${folder.path}/icons/',
      '${folder.path}/out/icons.json',
      '--prefix',
      'assets/icons',
    ]);
    expect((code, err), (0, ''));
    expect(out, contains('2 icons'));
    expect(manifest().keys, [
      'assets/icons/menu.svg',
      'assets/icons/more/duo.SVG',
    ]);
    expect(
      File('${folder.path}/out/icons.json').readAsLinesSync(),
      hasLength(4),
    );
  });

  test('keys start with the folder unless told otherwise', () {
    run(['${folder.path}/icons', '${folder.path}/out/icons.json']);
    expect(manifest().keys.first, '${folder.path}/icons/menu.svg');
    run(['${folder.path}/icons', '${folder.path}/out/icons.json', '--prefix=']);
    expect(manifest().keys.first, 'menu.svg');
  });

  test('says what a key looks like, and leaves out where it was run', () {
    final here = Directory.current;
    addTearDown(() => Directory.current = here);
    Directory.current = folder;
    for (final icons in ['icons', './icons', '././icons/', './/icons']) {
      final (code, out, _) = run([icons, 'out/icons.json']);
      expect(code, 0);
      expect(out, contains('such as "icons/menu.svg"'), reason: icons);
      expect(manifest().keys.first, 'icons/menu.svg', reason: icons);
    }
    Directory.current = Directory('icons');
    run(['.', '../out/icons.json']);
    expect(manifest().keys.first, 'menu.svg');
  });

  test('what is baked is what would have been parsed', () {
    run(['${folder.path}/icons', '${folder.path}/out/icons.json', '--prefix=']);
    final live = SvgIcon.parse(Icons.duotone);
    final baked = SvgIcon.fromManifest(
      manifest()['more/duo.SVG']! as Map<String, Object?>,
    );
    expect(baked.toManifest(), live.toManifest());
  });

  test('a broken icon stops the bake and names itself', () {
    File(
      '${folder.path}/icons/bad.svg',
    ).writeAsStringSync('<svg viewBox="0 0 24 24"><path d="M1 1Lx"/></svg>');
    final (code, _, err) = run([
      '${folder.path}/icons',
      '${folder.path}/out/icons.json',
    ]);
    expect(code, 65);
    expect(err, contains('bad.svg'));
    expect(File('${folder.path}/out/icons.json').existsSync(), isFalse);
  });

  test('so does a file that is not text', () {
    File('${folder.path}/icons/photo.svg').writeAsBytesSync([0xFF, 0xD8, 0xFF]);
    final (code, _, err) = run([
      '${folder.path}/icons',
      '${folder.path}/out/icons.json',
    ]);
    expect(code, 65);
    expect(err, contains('photo.svg'));
  });

  test('an icon that draws nothing is worth a word', () {
    File('${folder.path}/icons/empty.svg').writeAsStringSync('<svg/>');
    final (code, _, err) = run([
      '${folder.path}/icons',
      '${folder.path}/out/icons.json',
    ]);
    expect(code, 0);
    expect(err, contains('empty.svg draws nothing'));
  });

  test('explains itself', () {
    final (code, out, _) = run(['--help']);
    expect(code, 0);
    expect(out, contains('Usage'));
    expect(run([]).$1, 64);
    expect(run(['a', 'b', 'c']).$1, 64);
    expect(run(['--wat', 'a', 'b']).$1, 64);
    expect(run(['${folder.path}/nowhere', 'b']).$1, 66);
  });
}
