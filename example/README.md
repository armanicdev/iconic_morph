# The gallery

Everything `iconic_morph` does, on one page.

- [`lib/main.dart`](lib/main.dart): the gallery itself
- [`lib/effects.dart`](lib/effects.dart): one of every effect
- [`lib/icons.dart`](lib/icons.dart): the icons, as SVG markup
- [`tool/benchmark.dart`](tool/benchmark.dart): what each animation costs on your
  device
- [`tool/media.dart`](tool/media.dart): films the pictures in the package's README

The platform folders are not in the repository. Add the one you want, and run it:

```bash
flutter create --platforms=web .
```

```bash
flutter run -d chrome
```
