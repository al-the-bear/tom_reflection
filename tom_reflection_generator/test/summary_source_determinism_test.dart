/// The generated code does not depend on how the analyzer obtained the
/// dependencies: a run that builds their summaries (an empty cache), a run
/// that reads them (a warm cache) and a run without summaries (`--no-cache`,
/// every library analyzed from source) write the same bytes.
///
/// Found in tom_secrets_relay with generator 1.10.1 (reflection rgorder1): the
/// cold run ordered the class mirrors differently from every later run, so the
/// seed it wrote was reported STALE by the next `--check`. The order of the
/// mirrors follows the entry point's import graph, which summaries and source
/// report alike; this holds it.
///
/// Runs the command line in copies of the link fixture packages
/// (`test/fixtures/link_packages/`: three `path` packages, the hosted
/// `tom_reflection` and the SDK), each sequence with a cache of its own
/// (`TOM_TOOL_CACHE`). Test IDs: RGDET-1..2.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support/link_packages.dart';

final generatorRoot = Directory.current.path;

/// The generator's command line in [app], with the summary cache at [cache].
Future<String> cli(String app, String cache, List<String> arguments) async {
  final result = await Process.run(
    Platform.resolvedExecutable,
    [
      'run',
      p.join(generatorRoot, 'bin', 'tom_reflection_generator.dart'),
      ...arguments,
    ],
    workingDirectory: app,
    environment: {'TOM_TOOL_CACHE': cache},
  );
  final output = '${result.stdout}${result.stderr}';
  expect(result.exitCode, 0, reason: output);
  return output;
}

/// Cold, warm and without summaries: [arguments] name the seed to write, at
/// [seed]; each run's bytes are compared with the cold run's.
Future<void> expectSameOutput(
  String app,
  String cache,
  String seed,
  List<String> arguments,
) async {
  final cold = await cli(app, cache, arguments);
  expect(
    cold,
    contains('Generating summary'),
    reason: 'the first run did not build the summaries:\n$cold',
  );
  final built = File(seed).readAsStringSync();

  final warm = await cli(app, cache, [...arguments, '--force']);
  expect(warm, isNot(contains('Generating summary')), reason: warm);
  expect(File(seed).readAsStringSync(), built, reason: 'warm cache');

  await cli(app, cache, [...arguments, '--force', '--no-cache']);
  expect(File(seed).readAsStringSync(), built, reason: 'without summaries');
}

void main() {
  late Directory dir;
  late String app;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('rgdet_');
    await setUpPackages(dir.path);
    app = p.join(dir.path, 'link_app');
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('RGDET-1: a linked seed is the same whether the summaries were built, '
      'read or not used [2026-12-12]', () async {
    await expectSameOutput(
      app,
      p.join(dir.path, 'cache_linked'),
      p.join(app, 'bin', 'main.reflection.dart'),
      ['bin/main.dart'],
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('RGDET-2: a whole-program seed is the same whether the summaries were '
      'built, read or not used [2026-12-12]', () async {
    await expectSameOutput(
      app,
      p.join(dir.path, 'cache_whole'),
      p.join(app, 'bin', 'main.whole.dart'),
      ['bin/main.dart', '--no-link', '-e', '.whole.dart'],
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
