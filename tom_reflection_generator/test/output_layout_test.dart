/// Every generated seed and segment is laid out by the generator itself
/// (`code_layout.dart`), without a formatter: readable line breaks,
/// deterministic, and code that parses, analyzes and runs. The `formatted`
/// argument of `GeneratorImplementation`'s build methods is ignored (it is
/// removed in the next major version).
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/src/reflection_generator/code_layout.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

import 'support/libraries.dart';
import 'support/link_packages.dart';

/// [source] is generated code as the generator writes it: laid out (laying
/// it out again changes nothing) and free of syntax errors.
void expectLaidOut(String source, String what) {
  expect(layoutGeneratedCode(source), source, reason: '$what is not laid out');
  final parsed = parseString(content: source, throwIfDiagnostics: false);
  expect(parsed.errors, isEmpty, reason: '$what does not parse');
  final longest = source
      .split('\n')
      .map((line) => line.length)
      .reduce((a, b) => a > b ? a : b);
  expect(longest, lessThan(1000), reason: '$what has a line of $longest');
}

void main() {
  test('RGLAY-1: a seed is laid out, the same whether or not `formatted` is '
      'passed, and the same on every run [2026-12-11]', () async {
    final packageRoot = Directory.current.path;
    final fixture = p.join(
      packageRoot,
      'test',
      'fixtures',
      'summary_reflector_fixture.dart',
    );
    final resolver = await StandaloneLibraryResolver.create(
      packageRoot,
      targetFiles: [fixture],
    );
    try {
      final library = (await resolver.resolveFile(fixture))!;
      final visible = transitiveLibraries(library);
      const inputId = FileId(
        'tom_reflection_generator',
        'test/fixtures/summary_reflector_fixture.dart',
      );
      final outputId = inputId.changeExtension('.reflection.dart');

      Future<String> generate(bool formatted) =>
          GeneratorImplementation().buildMirrorLibrary(
            resolver,
            inputId,
            outputId,
            library,
            visible.cast(),
            // ignore: deprecated_member_use_from_same_package
            formatted,
            const [],
          );

      final first = await generate(true);
      expectLaidOut(first, 'the seed');
      expect(await generate(false), first);
      expect(await generate(true), first, reason: 'not deterministic');
    } finally {
      resolver.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  group('generated files', () {
    late Directory dir;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('rglay_');
      await setUpPackages(dir.path);
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('RGLAY-2: the linked seed and the segments a run writes are laid '
        'out, analyze without errors, run, pass --check and come out '
        'byte-identical when written again [2026-12-11]', () async {
      final app = p.join(dir.path, 'link_app');
      expect(
        (await generateSeed(app, 'main.dart', force: true)).failedCount,
        0,
      );
      final written = [
        p.join(app, 'bin', 'main.reflection.dart'),
        for (final package in libraryPackages) segmentFile(dir.path, package),
      ];
      final firstRun = {for (final path in written) path: read(path)};
      for (final MapEntry(key: path, value: source) in firstRun.entries) {
        expectLaidOut(source, path);
      }

      final analyze = await Process.run('dart', [
        'analyze',
        '--no-fatal-warnings',
        ...written,
      ], workingDirectory: app);
      expect(
        '${analyze.stdout}',
        isNot(contains('error -')),
        reason: '${analyze.stdout}${analyze.stderr}',
      );
      await run(app, 'main.dart');

      final check = await generateSeed(app, 'main.dart', checkOnly: true);
      expect(check.staleCount, 0, reason: check.staleFiles.join(', '));

      for (final package in libraryPackages) {
        await generateReflection(
          projectRoot: p.join(dir.path, package),
          targets: const [],
          options: const ReflectionGenerationOptions(
            segment: true,
            force: true,
          ),
        );
      }
      expect(
        (await generateSeed(app, 'main.dart', force: true)).failedCount,
        0,
      );
      for (final path in written) {
        expect(read(path), firstRun[path], reason: '$path changed');
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
