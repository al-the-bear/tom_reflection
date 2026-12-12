/// The reflection generator declares the framework options it reads
/// (`--force`, `--config`), since a tool on tom_build_base refuses an option
/// it does not declare (build_tom unkopt1).
///
/// Test IDs: RGOPT-1..2.
library;

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_reflection_generator/reflection_generator_v2.dart';

void main() {
  CliArgs parse(List<String> args) =>
      CliArgParser(toolDefinition: reflectionGeneratorTool).parse(args);

  test('RGOPT-1: --force / -f and --config are accepted into CliArgs '
      '[2026-12-12]', () {
    for (final args in [
      ['--force'],
      ['-f'],
    ]) {
      final parsed = parse(args);
      expect(parsed.argumentErrors, isEmpty, reason: '$args');
      expect(parsed.force, isTrue, reason: '$args');
    }
    final config = parse(['--config', 'other.yaml']);
    expect(config.argumentErrors, isEmpty);
    expect(config.configPath, 'other.yaml');
  });

  test('RGOPT-2: an option the generator does not have is refused '
      '[2026-12-12]', () {
    expect(parse(['--bogus']).argumentErrors, [
      contains('`reflectiongenerator` has no option `--bogus`'),
    ]);
  });
}
