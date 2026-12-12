/// `reflectiongenerator --help` writes the footer's `generate_for` glob as it
/// is (build_tom helpglob1): the glob is a code span, which help writes
/// literally, so console markdown does not take its asterisks for emphasis
/// (`lib/**/*.dart` printed as `lib//.dart`).
///
/// Test IDs: RGHELP-1.
library;

import 'dart:async';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_reflection_generator/reflection_generator_v2.dart';

void main() {
  test('RGHELP-1: the help footer prints the generate_for glob as written, '
      'rendered and piped [2026-12-12]', () {
    final help = runZoned(
      () => HelpGenerator.generateToolHelp(reflectionGeneratorTool),
      zoneValues: {kConsoleMarkdownZoneKey: true},
    );
    for (final styled in [false, true]) {
      expect(
        renderConsoleMarkdown(help, styled: styled),
        contains('- lib/**/*.dart'),
        reason: 'styled: $styled',
      );
    }
    expect(
      HelpGenerator.generateToolHelp(reflectionGeneratorTool),
      contains('- lib/**/*.dart'),
      reason: 'outside the console-markdown zone',
    );
  });
}
