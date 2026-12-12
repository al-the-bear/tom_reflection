/// Traversal tests for the v2 analyzer and reflector tools.
///
/// Tests tool definitions, executor construction, and command execution
/// via the v2 ToolRunner/CommandExecutor framework.
///
/// Several tests run `pub get` and analyze a project: seconds on an idle
/// machine, past the default 30 s while the suite's other files analyze in
/// parallel (REF-EXE-5 timed out so, reflection rfxflaky1).
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_reflector/src/v2/analyzer_tool.dart';
import 'package:tom_reflector/src/v2/analyzer_executor.dart';
import 'package:tom_reflector/src/v2/reflection_analyzer_tool.dart';
import 'package:tom_reflector/src/v2/reflector_tool.dart';
import 'package:tom_reflector/src/v2/reflector_executor.dart';

// =============================================================================
// Test Helpers
// =============================================================================

/// Create a [CommandContext] for testing.
CommandContext createTestContext({
  required String path,
  String executionRoot = '/workspace',
}) {
  return CommandContext(
    fsFolder: FsFolder(path: path),
    natures: [],
    executionRoot: executionRoot,
  );
}

/// Create a temp directory *inside* the workspace so the analyzer's `--scan`
/// boundary guard (tom_build_base `validateScanPathWithinRoot`) accepts it.
///
/// `Directory.systemTemp` (`/tmp`) resolves outside the workspace root, and the
/// v2 ToolRunner now rejects a `--scan` that escapes the workspace with
/// "scan path is outside the workspace and was rejected". The tests here don't
/// exercise out-of-tree scanning — they only need an empty/isolated directory —
/// so they create it under the package's `.dart_tool`, which is inside the
/// workspace *and* a hidden directory (so a recursive workspace scan skips it,
/// keeping the throwaway project invisible to other traversals).
Future<Directory> createWorkspaceTempDir(String prefix) {
  final base = Directory(p.join('.dart_tool', 'tom_reflector_scan_tmp'));
  base.createSync(recursive: true);
  return base.createTemp(prefix);
}

/// Create a temporary project directory with optional buildkit.yaml.
Future<Directory> createTempProject({
  String? analyzerConfig,
  String? reflectorConfig,
}) async {
  final tempDir = await Directory.systemTemp.createTemp('traversal_test_');
  
  // Create pubspec.yaml
  await File(p.join(tempDir.path, 'pubspec.yaml')).writeAsString('''
name: test_project
version: 1.0.0
environment:
  sdk: ^3.0.0
''');
  
  // Create buildkit.yaml if config provided
  if (analyzerConfig != null || reflectorConfig != null) {
    final sections = <String>[];
    if (analyzerConfig != null) sections.add(analyzerConfig);
    if (reflectorConfig != null) sections.add(reflectorConfig);
    await File(p.join(tempDir.path, 'buildkit.yaml'))
        .writeAsString(sections.join('\n'));
  }
  
  return tempDir;
}

void main() {
  // ===========================================================================
  // Analyzer Tool Definition
  // ===========================================================================

  group('ANZ-TOOL: Analyzer ToolDefinition', () {
    test('ANZ-TOOL-1: has correct name and mode', () {
      expect(analyzerTool.name, equals('tom_analyzer'));
      expect(analyzerTool.mode, equals(ToolMode.singleCommand));
    });

    test('ANZ-TOOL-2: has project traversal enabled', () {
      expect(analyzerTool.features.projectTraversal, isTrue);
      expect(analyzerTool.features.recursiveScan, isTrue);
    });

    test('ANZ-TOOL-3: has expected global options', () {
      final optionNames =
          analyzerTool.globalOptions.map((o) => o.name).toList();
      expect(optionNames, contains('barrel'));
      expect(optionNames, contains('output'));
      expect(optionNames, contains('format'));
    });

    test('ANZ-TOOL-4: has version info', () {
      expect(analyzerTool.version, isNotNull);
      expect(analyzerTool.version, isNotEmpty);
    });
  });

  // ===========================================================================
  // Reflector Tool Definition
  // ===========================================================================

  group('REF-TOOL: Reflector ToolDefinition', () {
    test('REF-TOOL-1: has correct name and mode', () {
      // The tool is named `reflector` (the `bin/reflector.dart` entrypoint),
      // distinct from the `tom_reflector` package that hosts it.
      expect(reflectorTool.name, equals('reflector'));
      expect(reflectorTool.mode, equals(ToolMode.singleCommand));
    });

    test('REF-TOOL-2: has project traversal enabled', () {
      expect(reflectorTool.features.projectTraversal, isTrue);
      expect(reflectorTool.features.recursiveScan, isTrue);
    });

    test('REF-TOOL-3: has expected global options', () {
      final optionNames =
          reflectorTool.globalOptions.map((o) => o.name).toList();
      expect(optionNames, contains('entry'));
      expect(optionNames, contains('barrel'));
      expect(optionNames, contains('output'));
    });

    test('REF-TOOL-4: entry option is multi-valued', () {
      final entryOpt =
          reflectorTool.globalOptions.firstWhere((o) => o.name == 'entry');
      expect(entryOpt.type, equals(OptionType.multiOption));
    });
  });

  // ===========================================================================
  // Analyzer Executor Construction
  // ===========================================================================

  group('ANZ-EXE: Analyzer Executor', () {
    test('ANZ-EXE-1: createAnalyzerExecutors returns default executor', () {
      final executors = createAnalyzerExecutors();
      expect(executors, contains('default'));
      expect(executors['default'], isA<AnalyzerExecutor>());
    });

    test('ANZ-EXE-2: skips project without buildkit.yaml config', () async {
      final tempDir = await createTempProject(); // No buildkit.yaml
      try {
        final executor = AnalyzerExecutor();
        final context = createTestContext(
          path: tempDir.path,
          executionRoot: tempDir.parent.path,
        );

        final result = await executor.execute(context, const CliArgs());

        // Should succeed silently (skip project)
        expect(result.success, isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('ANZ-EXE-3: skips project without analyzer section', () async {
      final tempDir = await createTempProject(
        analyzerConfig: 'other_tool:\n  key: value',
      );
      try {
        final executor = AnalyzerExecutor();
        final context = createTestContext(
          path: tempDir.path,
          executionRoot: tempDir.parent.path,
        );

        final result = await executor.execute(context, const CliArgs());

        // Should succeed silently (skip project)
        expect(result.success, isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('ANZ-EXE-4: lists project in listOnly mode', () async {
      final tempDir = await createTempProject(
        analyzerConfig: 'analyzer:\n  barrel: lib/barrel.dart',
      );
      try {
        final executor = AnalyzerExecutor();
        final context = createTestContext(
          path: tempDir.path,
          executionRoot: tempDir.parent.path,
        );

        final result =
            await executor.execute(context, const CliArgs(listOnly: true));

        expect(result.success, isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  // ===========================================================================
  // Reflector Executor Construction
  // ===========================================================================

  group('REF-EXE: Reflector Executor', () {
    test('REF-EXE-1: createReflectorExecutors returns default executor', () {
      final executors = createReflectorExecutors();
      expect(executors, contains('default'));
      expect(executors['default'], isA<ReflectorExecutor>());
    });

    test('REF-EXE-2: skips project without buildkit.yaml config', () async {
      final tempDir = await createTempProject(); // No buildkit.yaml
      try {
        final executor = ReflectorExecutor();
        final context = createTestContext(
          path: tempDir.path,
          executionRoot: tempDir.parent.path,
        );

        final result = await executor.execute(context, const CliArgs());

        // Should succeed silently (skip project)
        expect(result.success, isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('REF-EXE-3: skips project without reflector section', () async {
      final tempDir = await createTempProject(
        reflectorConfig: 'other_tool:\n  key: value',
      );
      try {
        final executor = ReflectorExecutor();
        final context = createTestContext(
          path: tempDir.path,
          executionRoot: tempDir.parent.path,
        );

        final result = await executor.execute(context, const CliArgs());

        // Should succeed silently (skip project)
        expect(result.success, isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('REF-EXE-4: lists project in listOnly mode', () async {
      final tempDir = await createTempProject(
        reflectorConfig: 'reflector:\n  entry:\n    - lib/src/entry.dart',
      );
      try {
        final executor = ReflectorExecutor();
        final context = createTestContext(
          path: tempDir.path,
          executionRoot: tempDir.parent.path,
        );

        final result =
            await executor.execute(context, const CliArgs(listOnly: true));

        expect(result.success, isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('REF-EXE-5: an explicit --barrel runs without a reflector section',
        () async {
      // Skipping a project without a `tom_reflector:` section is right for a
      // scan; with `--barrel` the caller named the project's input, and a
      // silent success that writes nothing hides that nothing happened.
      final tempDir = await createWorkspaceTempDir('reflector_barrel_');
      try {
        await File(p.join(tempDir.path, 'pubspec.yaml')).writeAsString(
          'name: ref_barrel_test\nversion: 1.0.0\n'
          'environment:\n  sdk: ^3.0.0\n',
        );
        await File(p.join(tempDir.path, 'buildkit.yaml'))
            .writeAsString('tom_analyzer:\n  barrels:\n    - lib/main.dart\n');
        await File(p.join(tempDir.path, 'lib', 'main.dart'))
            .create(recursive: true);
        await File(p.join(tempDir.path, 'lib', 'main.dart'))
            .writeAsString('library;\n\nclass Widget {}\n');
        final pubGet = await Process.run(
          Platform.resolvedExecutable,
          ['pub', 'get'],
          workingDirectory: tempDir.path,
        );
        expect(pubGet.exitCode, 0, reason: 'pub get: ${pubGet.stderr}');
        final context = createTestContext(
          path: tempDir.path,
          executionRoot: tempDir.parent.path,
        );

        final result = await ReflectorExecutor().execute(
          context,
          const CliArgs(extraOptions: {
            'barrel': 'lib/main.dart',
            'output': 'lib/main.r.dart',
          }),
        );

        expect(result.success, isTrue);
        final output = File(p.join(tempDir.path, 'lib', 'main.r.dart'));
        expect(output.existsSync(), isTrue);
        expect(output.readAsStringSync(), contains('Widget'));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('REF-EXE-6: --entry from the command line runs entry-point mode',
        () async {
      // A single `-e` reaches the executor as a String and a repeated one as
      // a List: the executor cast both to List<String> and threw, so `--entry`
      // never worked from the command line (reflection rfxdocopts1).
      final tempDir = await createWorkspaceTempDir('reflector_entry_');
      try {
        await File(p.join(tempDir.path, 'pubspec.yaml')).writeAsString(
          'name: ref_entry_test\nversion: 1.0.0\n'
          'environment:\n  sdk: ^3.0.0\n',
        );
        await File(p.join(tempDir.path, 'lib', 'main.dart'))
            .create(recursive: true);
        await File(p.join(tempDir.path, 'lib', 'main.dart'))
            .writeAsString('library;\n\nclass Gadget {}\n');
        final pubGet = await Process.run(
          Platform.resolvedExecutable,
          ['pub', 'get'],
          workingDirectory: tempDir.path,
        );
        expect(pubGet.exitCode, 0, reason: 'pub get: ${pubGet.stderr}');
        // The project path as the CLI passes it when run inside the project
        // (`<project>/.`): the entry point must still reach the analyzer as
        // an absolute normalized path.
        final context = createTestContext(
          path: p.join(tempDir.path, '.'),
          executionRoot: tempDir.parent.path,
        );

        final args = CliArgParser(toolDefinition: reflectorTool)
            .parse(['-e', 'lib/main.dart', '--output', 'lib/main.r.dart']);
        final result = await ReflectorExecutor().execute(context, args);

        expect(result.success, isTrue, reason: result.error);
        final output = File(p.join(tempDir.path, 'lib', 'main.r.dart'));
        expect(output.existsSync(), isTrue);
        expect(output.readAsStringSync(), contains('Gadget'));
      } finally {
        await tempDir.delete(recursive: true);
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('REF-EXE-7: entry points are read from one value, a repeated option '
        'and comma-separated lists', () {
      List<String> parsed(List<String> argv) => reflectorEntryPoints(
            CliArgParser(toolDefinition: reflectorTool)
                .parse(argv)
                .extraOptions['entry'],
          );
      expect(parsed([]), isEmpty);
      expect(parsed(['-e', 'lib/a.dart']), ['lib/a.dart']);
      expect(parsed(['-e', 'lib/a.dart,lib/b.dart']), ['lib/a.dart', 'lib/b.dart']);
      expect(parsed(['-e', 'lib/a.dart', '--entry', 'lib/b.dart, lib/c.dart']),
          ['lib/a.dart', 'lib/b.dart', 'lib/c.dart']);
    });
  });

  // ===========================================================================
  // ToolRunner Integration
  // ===========================================================================

  group('ANZ-RUN: Analyzer ToolRunner integration', () {
    test('ANZ-RUN-1: --help exits successfully', () async {
      final output = StringBuffer();
      final runner = ToolRunner(
        tool: analyzerTool,
        executors: createAnalyzerExecutors(),
        output: output,
      );

      final result = await runner.run(['--help']);
      expect(result.success, isTrue);
      expect(output.toString(), contains('tom_analyzer'));
      expect(output.toString(), contains('--help'));
    });

    test('ANZ-RUN-2: --version exits successfully', () async {
      final output = StringBuffer();
      final runner = ToolRunner(
        tool: analyzerTool,
        executors: createAnalyzerExecutors(),
        output: output,
      );

      final result = await runner.run(['--version']);
      expect(result.success, isTrue);
    });

    test('ANZ-RUN-3: --list scans projects', () async {
      final output = StringBuffer();
      final runner = ToolRunner(
        tool: analyzerTool,
        executors: createAnalyzerExecutors(),
        output: output,
      );

      // Run in a temp dir with no projects — should succeed with 0 projects.
      // The dir must be inside the workspace or the ToolRunner's `--scan`
      // boundary guard rejects it (see createWorkspaceTempDir).
      final tempDir = await createWorkspaceTempDir('analyzer_list_');
      try {
        final result = await runner
            .run(['--list', '--scan', tempDir.path, '--not-recursive']);
        expect(result.success, isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  // ===========================================================================
  // Reflection Analyzer Executor — output writing
  // ===========================================================================

  group('RANZ-OUT: Reflection Analyzer output writing', () {
    test('RANZ-OUT-1: creates the output parent dir when it does not exist',
        () async {
      // A package without authored docs has no `doc/` directory yet; the
      // analyzer must create the output's parent before writing (regression:
      // packages without a `doc/` folder previously failed with
      // PathNotFoundException).
      // Inside the workspace so the `--scan` boundary guard accepts it.
      final tempDir = await createWorkspaceTempDir('reflection_analyzer_out_');
      try {
        await File(p.join(tempDir.path, 'pubspec.yaml')).writeAsString('''
name: ra_out_test
version: 1.0.0
environment:
  sdk: ^3.0.0
''');
        await File(p.join(tempDir.path, 'lib', 'ra_out_test.dart'))
            .create(recursive: true);
        await File(p.join(tempDir.path, 'lib', 'ra_out_test.dart'))
            .writeAsString('/// A documented public class.\nclass Widget {}\n');

        // Resolve the SDK-only dependencies so the analyzer can run (offline).
        final pubGet = await Process.run(
          Platform.resolvedExecutable,
          ['pub', 'get'],
          workingDirectory: tempDir.path,
        );
        expect(pubGet.exitCode, 0, reason: 'pub get: ${pubGet.stderr}');

        // Output into a `doc/` subdir that does not exist yet.
        final outPath = p.join(tempDir.path, 'doc', 'analyzer_analysis.json');
        expect(File(outPath).existsSync(), isFalse);

        final runner = ToolRunner(
          tool: reflectionAnalyzerTool,
          executors: createReflectionAnalyzerExecutors(),
          output: StringBuffer(),
        );
        final result = await runner.run([
          '--scan',
          tempDir.path,
          '--output',
          outPath,
          '--format',
          'json',
        ]);

        expect(result.success, isTrue);
        expect(File(outPath).existsSync(), isTrue,
            reason: 'the dump must be written even with no pre-existing doc/');
        expect(File(outPath).readAsStringSync(), contains('Widget'));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('REF-IDEM: Reflector regeneration', () {
    test(
        'REF-IDEM-1: a second run does not reflect the first run\'s output',
        () async {
      // The analyzer collects every library of the package, and the
      // generated `lib/main.r.dart` is one of them once it exists. Reflecting
      // it added its own `reflectionApi` (and an import of itself) to the next
      // output, which then did not compile (a top-level inference cycle).
      final tempDir = await createWorkspaceTempDir('reflector_idem_');
      try {
        await File(p.join(tempDir.path, 'pubspec.yaml')).writeAsString('''
name: ref_idem_test
version: 1.0.0
environment:
  sdk: ^3.0.0
''');
        await File(p.join(tempDir.path, 'buildkit.yaml')).writeAsString('''
tom_reflector:
  barrels:
    - lib/main.dart
''');
        await File(p.join(tempDir.path, 'lib', 'main.dart'))
            .create(recursive: true);
        await File(p.join(tempDir.path, 'lib', 'main.dart')).writeAsString(
          'library;\n\nclass Widget {}\n\nfinal greeting = \'hi\';\n',
        );
        final pubGet = await Process.run(
          Platform.resolvedExecutable,
          ['pub', 'get'],
          workingDirectory: tempDir.path,
        );
        expect(pubGet.exitCode, 0, reason: 'pub get: ${pubGet.stderr}');

        final output = File(p.join(tempDir.path, 'lib', 'main.r.dart'));
        final context = createTestContext(
          path: tempDir.path,
          executionRoot: tempDir.parent.path,
        );
        expect(
          (await ReflectorExecutor().execute(context, const CliArgs()))
              .success,
          isTrue,
        );
        final first = output.readAsStringSync();
        expect(first, contains('Widget'));

        expect(
          (await ReflectorExecutor().execute(context, const CliArgs()))
              .success,
          isTrue,
        );
        final second = output.readAsStringSync();
        expect(second, isNot(contains('main.r.dart')),
            reason: 'the output must not import or describe itself');
        expect(second, equals(first));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('REF-IDEM-2: no run reflects another barrel\'s output', () async {
      // A package with two barrels has two outputs; each run excluded only
      // its own, so each reflected the other and the two never agreed.
      final tempDir = await createWorkspaceTempDir('reflector_idem2_');
      try {
        await File(p.join(tempDir.path, 'pubspec.yaml')).writeAsString(
          'name: ref_idem2_test\nversion: 1.0.0\n'
          'environment:\n  sdk: ^3.0.0\n',
        );
        await File(p.join(tempDir.path, 'buildkit.yaml'))
            .writeAsString('tom_reflector:\n  barrels:\n    - lib/main.dart\n');
        await File(p.join(tempDir.path, 'lib', 'main.dart'))
            .create(recursive: true);
        await File(p.join(tempDir.path, 'lib', 'main.dart'))
            .writeAsString('library;\n\nclass Widget {}\n');
        await File(p.join(tempDir.path, 'lib', 'other.dart'))
            .writeAsString('library;\n\nclass Gadget {}\n');
        final pubGet = await Process.run(
          Platform.resolvedExecutable,
          ['pub', 'get'],
          workingDirectory: tempDir.path,
        );
        expect(pubGet.exitCode, 0, reason: 'pub get: ${pubGet.stderr}');
        final context = createTestContext(
          path: tempDir.path,
          executionRoot: tempDir.parent.path,
        );
        Future<void> reflect(String barrel) async {
          final result = await ReflectorExecutor().execute(
            context,
            CliArgs(extraOptions: {'barrel': 'lib/$barrel.dart'}),
          );
          expect(result.success, isTrue);
        }

        await reflect('main');
        await reflect('other');
        await reflect('main');

        final main =
            File(p.join(tempDir.path, 'lib', 'main.r.dart')).readAsStringSync();
        final other = File(p.join(tempDir.path, 'lib', 'other.r.dart'))
            .readAsStringSync();
        expect(main, isNot(contains('other.r.dart')));
        expect(other, isNot(contains('main.r.dart')));
        expect(main, equals(other),
            reason: 'both describe the same package');
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('REF-RUN: Reflector ToolRunner integration', () {
    test('REF-RUN-1: --help exits successfully', () async {
      final output = StringBuffer();
      final runner = ToolRunner(
        tool: reflectorTool,
        executors: createReflectorExecutors(),
        output: output,
      );

      final result = await runner.run(['--help']);
      expect(result.success, isTrue);
      expect(output.toString(), contains('tom_reflector'));
      expect(output.toString(), contains('--help'));
    });

    test('REF-RUN-2: --version exits successfully', () async {
      final output = StringBuffer();
      final runner = ToolRunner(
        tool: reflectorTool,
        executors: createReflectorExecutors(),
        output: output,
      );

      final result = await runner.run(['--version']);
      expect(result.success, isTrue);
    });
  });
}
