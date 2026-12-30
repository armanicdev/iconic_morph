import 'dart:convert';
import 'dart:io';

// Pure Dart, and the very reader the runtime uses, so what is baked cannot
// differ from what would have been parsed.
import 'package:iconic_morph/src/svg/svg_icon.dart';
import 'package:iconic_morph/src/svg/svg_path.dart';

const String _usage = '''
Bakes a folder of SVG icons into one manifest, so an app can ship and read that
instead of the SVGs.

Usage:
  dart run iconic_morph:bake <svg-dir> <out.json> [--prefix <key-prefix>]

  <svg-dir>       folder of .svg files, searched recursively
  <out.json>      manifest to write
  --prefix <p>    what every key starts with (default: "<svg-dir>/"); keys have
                  to match the icon names you give the widgets
  -h, --help      show this

Then list <out.json> under "flutter: assets:" in pubspec.yaml, and at startup:
  IconGeometry.useManifest('<out.json>');
''';

// Exit codes from sysexits.h.
const int _badUsage = 64;
const int _badData = 65;
const int _noInput = 66;

/// Entry point of `dart run iconic_morph:bake`.
void main(List<String> args) => exitCode = bake(args);

/// Bakes as [args] say and returns the exit code.
int bake(List<String> args, {StringSink? out, StringSink? err}) {
  out ??= stdout;
  err ??= stderr;

  final positional = <String>[];
  String? prefix;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '-h' || arg == '--help') {
      out.write(_usage);
      return 0;
    } else if (arg == '--prefix' && i + 1 < args.length) {
      prefix = args[++i];
    } else if (arg.startsWith('--prefix=')) {
      prefix = arg.substring('--prefix='.length);
    } else if (arg.startsWith('-')) {
      err.write('bake: cannot make sense of "$arg"\n\n$_usage');
      return _badUsage;
    } else {
      positional.add(arg);
    }
  }
  if (positional.length != 2) {
    err.write(_usage);
    return _badUsage;
  }

  final folder = Directory(positional[0]);
  if (!folder.existsSync()) {
    err.writeln('bake: no such folder: ${folder.path}');
    return _noInput;
  }

  String slashed(String path) => path.replaceAll(r'\', '/');
  final root = slashed(folder.path).replaceFirst(RegExp(r'/+$'), '');
  // However the folder was typed, a widget asks for assets/icons/a.svg.
  var base = slashed(
    prefix ?? root.replaceFirst(RegExp(r'^\.(/+\.)*(/+|$)'), ''),
  );
  if (base.isNotEmpty && !base.endsWith('/')) base = '$base/';

  final files =
      folder
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.svg'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  // One icon to a line: compact enough to ship, and a change to one icon is a
  // change to one line.
  final lines = <String>[];
  String? first;
  var broken = 0;
  for (final file in files) {
    final name = slashed(file.path).substring(root.length + 1);
    try {
      final icon = SvgIcon.parse(file.readAsStringSync());
      for (final shape in icon.shapes) {
        parseSvgPathData(shape.data, _Nowhere());
      }
      if (icon.shapes.isEmpty) {
        err.writeln('bake: $name draws nothing');
      }
      final key = json.encode('$base$name');
      first ??= key;
      lines.add('$key:${json.encode(icon.toManifest())}');
    } on FormatException catch (e) {
      err.writeln('bake: $name: $e');
      broken++;
    } on FileSystemException catch (e) {
      // Not text, or not ours to read.
      err.writeln('bake: $name: ${e.message}');
      broken++;
    }
  }

  // Better no manifest than one with icons quietly missing from it.
  if (broken > 0) {
    err.writeln('bake: $broken of ${files.length} icons could not be read');
    return _badData;
  }
  final target = File(positional[1]);
  target.parent.createSync(recursive: true);
  target.writeAsStringSync('{\n${lines.join(',\n')}\n}\n');
  out.writeln(
    'bake: ${lines.length} icons → ${target.path}'
    '${first == null ? '' : ', such as $first'}',
  );
  return 0;
}

/// Reading a path to nowhere is how to find out that it can be read.
final class _Nowhere extends SvgPathSink {
  @override
  void moveTo(double x, double y) {}
  @override
  void lineTo(double x, double y) {}
  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {}
  @override
  void close() {}
}
