/// A reflection segment lives in its package's `lib/` and imports every
/// library its mirrors name, the libraries of annotations a dependency only
/// re-exports included. An import of a package the package does not declare
/// under `dependencies:` is reported (`dart pub publish` refuses one under
/// `lib/`, and `dart analyze` says `depend_on_referenced_packages`): a warning
/// naming the package and the library imported, and the run's result carries
/// it. The run does not fail.
///
/// Found in tom_core (reflection reflopt10): tom_flutter_ui_forms' segment
/// imported `package:meta` through Flutter.
///
/// Three packages written for the test: `note_c` declares an annotation,
/// `note_b` depends on it and re-exports it, `seg_user` depends on `note_b`
/// only and annotates a reflected method with it. Test IDs: RGSEGDEP-1..2.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

final generatorRoot = Directory.current.path;

const _userLibrary = '''
library;

import 'package:note_b/note_b.dart';
import 'package:tom_reflection/tom_reflection.dart';

class UserReflector extends Reflection {
  const UserReflector()
    : super(
        invokingCapability,
        declarationsCapability,
        typeCapability,
        metadataCapability,
      );
}

const userReflector = UserReflector();

@userReflector
class Tagged {
  @Note('a method')
  String tag() => 'tagged';
}
''';

/// The package's opt-in to a reflection segment.
const _buildYaml = '''
targets:
  \$default:
    builders:
      tom_reflection_generator:reflection_generator:
        options:
          reflection_segment: true
''';

String _pubspec(String name, Map<String, String> pathDependencies) =>
    '''
name: $name
version: 1.0.0
publish_to: none
environment:
  sdk: ^3.0.0
dependencies:
  tom_reflection: 1.1.0
${[for (final e in pathDependencies.entries) '  ${e.key}:\n    path: ${e.value}'].join('\n')}
''';

void _write(String path, String content) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(content);

Future<void> _pubGet(String package) async {
  final result = await Process.run('dart', [
    'pub',
    'get',
    '--offline',
  ], workingDirectory: package);
  expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
}

void main() {
  late Directory dir;
  late String user;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('rgsegdep_');
    final c = p.join(dir.path, 'note_c');
    _write(p.join(c, 'pubspec.yaml'), _pubspec('note_c', {}));
    _write(
      p.join(c, 'lib', 'note_c.dart'),
      'class Note {\n  const Note(this.text);\n  final String text;\n}\n',
    );
    final b = p.join(dir.path, 'note_b');
    _write(
      p.join(b, 'pubspec.yaml'),
      _pubspec('note_b', {'note_c': '../note_c'}),
    );
    _write(
      p.join(b, 'lib', 'note_b.dart'),
      "export 'package:note_c/note_c.dart';\n",
    );
    user = p.join(dir.path, 'seg_user');
    _write(
      p.join(user, 'pubspec.yaml'),
      _pubspec('seg_user', {'note_b': '../note_b'}),
    );
    _write(p.join(user, 'lib', 'seg_user.dart'), _userLibrary);
    _write(p.join(user, 'build.yaml'), _buildYaml);
    for (final package in [c, b, user]) {
      await _pubGet(package);
    }
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<ReflectionGenerationResult> segmentRun({bool checkOnly = false}) =>
      generateReflection(
        projectRoot: user,
        targets: const [],
        options: ReflectionGenerationOptions(
          segment: true,
          checkOnly: checkOnly,
        ),
      );

  test(
    'RGSEGDEP-1: an import of an undeclared package is reported, by the '
    'command line and in the result, and the run succeeds [2026-12-12]',
    () async {
      final result = await segmentRun();
      expect(result.failedCount, 0);
      final segment = File(segmentLibraryPath(user, 'seg_user'));
      expect(
        segment.readAsStringSync(),
        contains("'package:note_c/note_c.dart'"),
      );
      expect(result.segmentUndeclaredImports, {
        'note_c': ['package:note_c/note_c.dart'],
      });

      final check = await segmentRun(checkOnly: true);
      expect(check.staleCount, 0);
      expect(check.segmentUndeclaredImports.keys, ['note_c']);

      final cli = await Process.run(Platform.resolvedExecutable, [
        'run',
        p.join(generatorRoot, 'bin', 'tom_reflection_generator.dart'),
        '--check',
        '--segment-only',
      ], workingDirectory: user);
      final output = '${cli.stdout}${cli.stderr}';
      expect(cli.exitCode, 0, reason: output);
      expect(
        output,
        contains(
          'WARNING: the reflection segment of seg_user imports '
          'package:note_c/note_c.dart, but note_c is not among the dependencies '
          'of seg_user',
        ),
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('RGSEGDEP-2: with the package declared there is nothing to report '
      '[2026-12-12]', () async {
    _write(
      p.join(user, 'pubspec.yaml'),
      _pubspec('seg_user', {'note_b': '../note_b', 'note_c': '../note_c'}),
    );
    await _pubGet(user);
    final result = await segmentRun();
    expect(result.failedCount, 0);
    expect(result.segmentUndeclaredImports, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
