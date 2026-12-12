/// The link-step fixture (`test/fixtures/link_packages/`) and the helpers the
/// tests over it share: a chain `link_bottom` <- `link_left` <- `link_app`
/// and a diamond (`link_right` also extends the bottom's class). The three
/// library packages have segments; the app's `bin/main.dart` gets a linked
/// seed and `bin/whole.dart` the whole-program reference (`link: false`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

final fixtures = p.join(
  Directory.current.path,
  'test',
  'fixtures',
  'link_packages',
);
const libraryPackages = ['link_bottom', 'link_left', 'link_right'];

/// Copies the fixture packages under [parent], resolves them offline, and
/// (with [segments]) generates the library packages' segments.
Future<void> setUpPackages(String parent, {bool segments = true}) async {
  for (final package in [...libraryPackages, 'link_app']) {
    final source = p.join(fixtures, package);
    for (final entity in Directory(source).listSync(recursive: true)) {
      if (entity is File) {
        File(p.join(parent, package, p.relative(entity.path, from: source)))
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(entity.readAsBytesSync());
      }
    }
    final pubGet = await Process.run('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: p.join(parent, package));
    expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  }
  if (!segments) return;
  for (final package in libraryPackages) {
    final result = await generateReflection(
      projectRoot: p.join(parent, package),
      targets: const [],
      options: const ReflectionGenerationOptions(segment: true),
    );
    expect(result.failedCount, 0, reason: package);
  }
}

Future<ReflectionGenerationResult> generateSeed(
  String app,
  String entry, {
  bool link = true,
  bool checkOnly = false,
  bool force = false,
  Set<String> hosted = const {},
}) => generateReflection(
  projectRoot: app,
  targets: [p.join(app, 'bin', entry)],
  options: ReflectionGenerationOptions(
    link: link,
    checkOnly: checkOnly,
    force: force,
    hostedPackagesForTesting: hosted,
  ),
);

String read(String path) => File(path).readAsStringSync();

String segmentFile(String parent, String package) =>
    segmentLibraryPath(p.join(parent, package), package);

String manifestFile(String parent, String package) =>
    segmentManifestPath(p.join(parent, package), package);

Future<String> run(String app, String entry) async {
  final result = await Process.run('dart', [
    'run',
    'bin/$entry',
  ], workingDirectory: app);
  expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  // Lines end in `\r\n` on Windows; the tests expect `\n` on every host.
  return '${result.stdout}'.replaceAll('\r\n', '\n');
}

/// The simple names of the class mirrors a generated file holds.
List<String> classMirrors(String source) => [
  for (final match in RegExp(
    r"ClassMirrorImpl<[^>]+>\(\s*r'([^']+)'",
  ).allMatches(source))
    match[1]!,
];
