// Builds a portable Windows release ZIP for AnimeOne.
//
// Usage (from the `animeone` folder):
//   dart run tool/build_windows_zip.dart              # build + package
//   dart run tool/build_windows_zip.dart --skip-build # package current build
//
// Output:
//   build/AnimeOne-<version>-windows-x64.zip
//
// The ZIP contains the self-contained Release folder (exe, DLLs, data/) plus
// the project LICENSE. Junk left over from earlier MSIX attempts and the
// debug cookie log are stripped before packaging.

import 'dart:convert';
import 'dart:io';

final String sep = Platform.pathSeparator;

Future<void> main(List<String> args) async {
  final skipBuild = args.contains('--skip-build');
  final scriptDir = File.fromUri(Platform.script).parent;
  final projectDir = scriptDir.parent;
  final rootDir = projectDir.parent;

  final version = _readVersion(File('${projectDir.path}${sep}pubspec.yaml'));
  final releaseDir = Directory(
      '${projectDir.path}${sep}build${sep}windows${sep}x64${sep}runner${sep}Release');

  _log('AnimeOne Windows portable bundle: version $version');

  if (!skipBuild) {
    _log('Running flutter build windows --release ...');
    final exitCode = await _run(
      'flutter',
      ['build', 'windows', '--release'],
      workingDirectory: projectDir.path,
    );
    if (exitCode != 0) {
      _fail('flutter build windows failed with exit code $exitCode');
    }
  }

  if (!releaseDir.existsSync()) {
    _fail('Release folder not found: ${releaseDir.path}\n'
        'Run without --skip-build first.');
  }

  _cleanRelease(releaseDir);
  _normalizeExeName(releaseDir);
  final exe = File('${releaseDir.path}${sep}AnimeOne.exe');
  if (!exe.existsSync()) {
    _fail('AnimeOne.exe not found in ${releaseDir.path}');
  }
  _copyLicense(rootDir, releaseDir);
  _copyVcRuntime(projectDir, releaseDir);

  final zipPath =
      '${projectDir.path}${sep}build${sep}AnimeOne-$version-windows-x64.zip';
  _deleteIfExists(File(zipPath));

  _log('Compressing ${releaseDir.path} ...');
  final psCommand = "Compress-Archive -Path '${releaseDir.path}$sep*' "
      "-DestinationPath '$zipPath' -CompressionLevel Optimal -Force";
  final exitCode = await _run(
    'powershell',
    ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', psCommand],
  );
  if (exitCode != 0 || !File(zipPath).existsSync()) {
    _fail('Compress-Archive failed with exit code $exitCode');
  }

  final sizeMb = File(zipPath).lengthSync() / (1024 * 1024);
  _log('Done: $zipPath (${sizeMb.toStringAsFixed(1)} MB)');
}

String _readVersion(File pubspec) {
  final match = RegExp(r'^version:\s*([^\s+]+)', multiLine: true)
      .firstMatch(pubspec.readAsStringSync());
  return match?.group(1) ?? 'dev';
}

/// Removes artifacts from old MSIX packaging attempts and debug-only files.
void _cleanRelease(Directory releaseDir) {
  const files = [
    'animeone_cookie_debug.log',
    'animeone.msix',
    'AppxManifest.xml',
    'resources.pri',
  ];
  for (final name in files) {
    _deleteIfExists(File('${releaseDir.path}$sep$name'));
  }
  for (final entry in releaseDir.listSync()) {
    final name = entry.uri.pathSegments.last;
    if (entry is File && name.startsWith('resources.') && name.endsWith('.pri')) {
      entry.deleteSync();
    }
    if (entry is Directory && name == 'Images') {
      entry.deleteSync(recursive: true);
    }
  }
  _log('Removed stale MSIX/debug artifacts from Release folder');
}

void _copyLicense(Directory rootDir, Directory releaseDir) {
  final license = File('${rootDir.path}${sep}LICENSE');
  if (!license.existsSync()) {
    _fail('LICENSE not found at ${license.path}');
  }
  final target = File('${releaseDir.path}${sep}LICENSE');
  target.writeAsBytesSync(license.readAsBytesSync());
  _log('Copied LICENSE into the bundle');
}

void _deleteIfExists(File file) {
  if (file.existsSync()) file.deleteSync();
}

/// Windows paths are case-insensitive, so a stale `animeone.exe` cannot
/// coexist with `AnimeOne.exe`; force the on-disk casing to AnimeOne.exe.
void _normalizeExeName(Directory releaseDir) {
  const expected = 'AnimeOne.exe';
  for (final entry in releaseDir.listSync()) {
    final name = entry.uri.pathSegments.last;
    if (entry is! File || name.toLowerCase() != expected.toLowerCase()) {
      continue;
    }
    if (name != expected) {
      final temp = '${releaseDir.path}$sep$expected.tmp';
      entry.renameSync(temp);
      File(temp).renameSync('${releaseDir.path}$sep$expected');
      _log('Renamed $name to $expected');
    }
    return;
  }
}

/// Copies the Visual C++ runtime next to the exe so the bundle also runs on
/// machines without the VC++ Redistributable installed. Prefers the version
/// matching the VS install that built the app, falling back to the runtime
/// bundled with the `msix` package.
void _copyVcRuntime(Directory projectDir, Directory releaseDir) {
  final source = _findVsCrtDir() ?? _findMsixVcLibsDir(projectDir);
  if (source == null) {
    stderr.writeln('[build_windows_zip] WARNING: VC++ runtime not found; '
        'the bundle will require the VC++ Redistributable.');
    return;
  }
  var copied = 0;
  for (final entry in source.listSync()) {
    if (entry is File && entry.path.toLowerCase().endsWith('.dll')) {
      entry.copySync('${releaseDir.path}$sep${entry.uri.pathSegments.last}');
      copied++;
    }
  }
  _log('Copied $copied VC++ runtime DLLs from ${source.path}');
}

Directory? _findVsCrtDir() {
  final programFilesX86 = Platform.environment['ProgramFiles(x86)'] ??
      r'C:\Program Files (x86)';
  final vswhere = File(
      '$programFilesX86${sep}Microsoft Visual Studio${sep}Installer${sep}vswhere.exe');
  if (!vswhere.existsSync()) return null;
  final result =
      Process.runSync(vswhere.path, ['-latest', '-products', '*', '-property', 'installationPath']);
  final vsPath = (result.stdout as String).trim();
  if (vsPath.isEmpty) return null;
  final redistRoot =
      Directory('$vsPath${sep}VC${sep}Redist${sep}MSVC');
  if (!redistRoot.existsSync()) return null;

  final crtDirs = <Directory>[];
  for (final version in redistRoot.listSync()) {
    final x64 = Directory('${version.path}${sep}x64');
    if (version is! Directory || !x64.existsSync()) continue;
    for (final crt in x64.listSync()) {
      if (crt is Directory && crt.path.endsWith('.CRT')) crtDirs.add(crt);
    }
  }
  if (crtDirs.isEmpty) return null;
  // Version folder names sort lexicographically in release order.
  crtDirs.sort((a, b) => a.path.compareTo(b.path));
  return crtDirs.last;
}

Directory? _findMsixVcLibsDir(Directory projectDir) {
  final config = File('${projectDir.path}$sep.dart_tool${sep}package_config.json');
  if (!config.existsSync()) return null;
  final json = jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
  final packages = (json['packages'] as List).cast<Map<String, dynamic>>();
  for (final package in packages) {
    if (package['name'] != 'msix') continue;
    final rawRoot = package['rootUri'] as String;
    final parsed = Uri.parse(rawRoot);
    final root = (parsed.scheme.isNotEmpty
            ? parsed
            : config.parent.uri.resolve(rawRoot))
        .toFilePath();
    final dir = Directory(
        '$root${sep}lib${sep}assets${sep}VCLibs${sep}x64');
    return dir.existsSync() ? dir : null;
  }
  return null;
}

Future<int> _run(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
}) async {
  final process = await Process.start(
    executable,
    arguments,
    workingDirectory: workingDirectory,
    runInShell: true,
    mode: ProcessStartMode.inheritStdio,
  );
  return process.exitCode;
}

void _log(String message) => stdout.writeln('[build_windows_zip] $message');

Never _fail(String message) {
  stderr.writeln('[build_windows_zip] ERROR: $message');
  exit(1);
}
