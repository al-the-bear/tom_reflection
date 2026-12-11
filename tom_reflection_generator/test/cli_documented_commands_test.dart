/// The command lines the documentation gives (README.md,
/// doc/reflection_generator.md, doc/reflectiongenerator_user_reference.md),
/// run through the package's own command line, `bin/tom_reflection_generator.dart`
/// (`reflectiongenerator`, `dart run tom_reflection_generator`).
///
/// Generating from the configuration is the command with no arguments; there
/// is no `build` or `generate` command. A target that names nothing is an
/// error: a run that generates nothing must not read as success in a script.
///
/// Runs in a copy of the `seg_base` fixture package
/// (`test/fixtures/segment_packages/`) with a program, `bin/main.dart`, that
/// its build.yaml names.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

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

String output(ProcessResult result) => '${result.stdout}${result.stderr}';

void main() {
  late Directory tempDir;
  late String project;
  late File seed;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('cli_documented_');
    project = p.join(tempDir.path, 'seg_base');
    for (final entity in Directory(fixture).listSync(recursive: true)) {
      if (entity is File) {
        File(p.join(project, p.relative(entity.path, from: fixture)))
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(entity.readAsBytesSync());
      }
    }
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
''');
    final pubGet = await Process.run('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: project);
    expect(pubGet.exitCode, 0, reason: output(pubGet));
    seed = File(p.join(project, 'bin', 'main.reflection.dart'));
  });

  tearDownAll(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  const timeout = Timeout(Duration(minutes: 3));

  test('no arguments generates what the configuration names', () async {
    final result = await cli(project, const []);
    expect(result.exitCode, 0, reason: output(result));
    expect(seed.existsSync(), isTrue);
  }, timeout: timeout);

  test('--check passes on the file just generated', () async {
    final result = await cli(project, const ['--check']);
    expect(result.exitCode, 0, reason: output(result));
  }, timeout: timeout);

  for (final targets in const [
    ['bin/main.dart'],
    ['bin/*.dart'],
    ['--all', 'bin/'],
  ]) {
    test('`${targets.join(' ')}` generates the named target', () async {
      seed.deleteSync();
      final result = await cli(project, targets);
      expect(result.exitCode, 0, reason: output(result));
      expect(seed.existsSync(), isTrue);
    }, timeout: timeout);
  }

  test('a target that names nothing fails, naming it', () async {
    final result = await cli(project, const ['bin/missing.dart']);
    expect(result.exitCode, isNot(0));
    expect(output(result), contains('Target not found: bin/missing.dart'));
  }, timeout: timeout);

  test(
    '`build` is no command: it fails as a target that names nothing',
    () async {
      final result = await cli(project, const ['build']);
      expect(result.exitCode, isNot(0));
      expect(output(result), contains('Target not found: build'));
    },
    timeout: timeout,
  );
}
