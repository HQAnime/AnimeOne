# animeone

An unofficial app for anime1.me

## How to run it
1. Setup flutter on your computer
2. `flutter doctor` and do what's suggested
3. Connect your device and `flutter run`

## How to build a portable Windows ZIP
```sh
dart run tool/build_windows_zip.dart
```
This builds the release app, strips leftover MSIX/debug files, adds `LICENSE`
and the Visual C++ runtime, then writes
`build/AnimeOne-<version>-windows-x64.zip`. Use `--skip-build` to re-package an
existing build.
