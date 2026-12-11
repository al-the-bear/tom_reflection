/// The former entry point of the standalone runner, now the
/// `reflectiongenerator` command line.
///
/// The runner's `build` and `generate` commands are gone: generating from the
/// configuration is the command line without targets. Use
/// `runReflectionGenerator` (`package:tom_reflection_generator/reflection_generator_v2.dart`)
/// instead; this library is removed in the next major version.
library;

import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart'
    show runWithConsoleMarkdown;

import 'src/v2/reflection_generator_main.dart';

/// Runs the `reflectiongenerator` command line on [args]; a failure sets the
/// exit code to 1.
@Deprecated(
  'Use runReflectionGenerator from '
  'package:tom_reflection_generator/reflection_generator_v2.dart. '
  'Removed in the next major version.',
)
Future<void> runReflectionGeneratorCli(List<String> args) =>
    runWithConsoleMarkdown(() async {
      if (!await runReflectionGenerator(args)) exitCode = 1;
    });
