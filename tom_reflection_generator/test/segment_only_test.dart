/// `--segment-only`: the check a package's reflection segment gets before the
/// package is published (`_bin/publishing/publish_staged.sh` runs
/// `--check --segment-only`).
///
/// Runs the command line in a copy of the `seg_base` fixture package
/// (`test/fixtures/segment_packages/`), whose build.yaml is given a
/// configured target as well, to show that the targets are left alone.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

final generatorRoot = Directory.current.path;
final fixture = p.join(
  generatorRoot,
  'test',
  'fixtures',
  'segment_packages',
  'seg_base',
);

/// The generator's command line, run in [project].
Future<ProcessResult> cli(String project, List<String> arguments) =>
    Process.run(Platform.resolvedExecutable, [
      'run',
      p.join(generatorRoot, 'bin', 'tom_reflection_generator.dart'),
      ...arguments,
    ], workingDirectory: project);

void main() {
  late Directory tempDir;
  late String project;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('segment_only_');
    project = p.join(tempDir.path, 'seg_base');
    for (final entity in Directory(fixture).listSync(recursive: true)) {
      if (entity is File) {
        File(p.join(project, p.relative(entity.path, from: fixture)))
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(entity.readAsBytesSync());
      }
    }
    // A configured target whose output is never generated: a whole --check
    // reports it, a --segment-only check must not look at it.
    File(p.join(project, 'bin', 'main.dart'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        "import 'package:seg_base/seg_base.dart';\n\n"
        'void main() => print(Base);\n',
      );
    File(p.join(project, 'build.yaml')).writeAsStringSync('''
targets:
  \$default:
    builders:
      tom_reflection_generator:reflection_generator:
        generate_for:
          - bin/main.dart
        options:
          reflection_segment: true
''');
    final pubGet = await Process.run('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: project);
    expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
    final segment = await generateReflection(
      projectRoot: project,
      targets: const [],
      options: const ReflectionGenerationOptions(segment: true),
    );
    expect(segment.failedCount, 0);
  });

  tearDownAll(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test(
    'a fresh segment passes; the configured targets are not checked',
    () async {
      final whole = await cli(project, ['--check']);
      expect(whole.exitCode, isNot(0), reason: 'bin/main.dart has no seed');

      final segmentOnly = await cli(project, ['--check', '--segment-only']);
      expect(
        segmentOnly.exitCode,
        0,
        reason: '${segmentOnly.stdout}${segmentOnly.stderr}',
      );
      expect(
        File(p.join(project, 'bin', 'main.reflection.dart')).existsSync(),
        isFalse,
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('a stale segment fails, naming segment and manifest', () async {
    final library = File(p.join(project, 'lib', 'seg_base.dart'));
    final original = library.readAsStringSync();
    library.writeAsStringSync(
      original.replaceFirst(
        "String hello() => 'base';",
        "String hello() => 'base';\n  String added() => 'new';",
      ),
    );
    try {
      final result = await cli(project, ['--check', '--segment-only']);
      expect(result.exitCode, isNot(0));
      final output = '${result.stdout}${result.stderr}';
      expect(output, contains('lib/src/seg_base.reflection_segment.dart'));
      expect(
        output,
        contains('lib/src/seg_base.reflection_segment.manifest.yaml'),
      );
    } finally {
      library.writeAsStringSync(original);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a missing segment fails', () async {
    final segment = File(segmentLibraryPath(project, 'seg_base'));
    final content = segment.readAsStringSync();
    segment.deleteSync();
    try {
      final result = await cli(project, ['--check', '--segment-only']);
      expect(result.exitCode, isNot(0));
      expect(
        '${result.stdout}${result.stderr}',
        contains('lib/src/seg_base.reflection_segment.dart'),
      );
    } finally {
      segment.writeAsStringSync(content);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a package without a segment is refused, not passed', () async {
    final buildYaml = File(p.join(project, 'build.yaml'));
    final original = buildYaml.readAsStringSync();
    buildYaml.writeAsStringSync(
      original.replaceFirst(
        'reflection_segment: true',
        'reflection_segment: false',
      ),
    );
    try {
      final result = await cli(project, ['--check', '--segment-only']);
      expect(result.exitCode, isNot(0));
      expect(
        '${result.stdout}${result.stderr}',
        contains('has no reflection segment'),
      );
    } finally {
      buildYaml.writeAsStringSync(original);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
