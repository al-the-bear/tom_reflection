/// Tom Reflection Generator CLI — runtime-mirror reflection code generation.
///
/// Built on the tom_build_base v2 tool framework so it works standalone and as
/// a nested buildkit tool (`buildkit :reflectiongenerator`).
///
/// Run `tom_reflection_generator --help` for usage information.
library;

import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_reflection_generator/src/v2/reflection_generator_main.dart';

// Inside the shared console-markdown zone (tom_build_base), as buildkit and
// testkit run: output renders the same, and a reader that stops early
// (`| head -1`) ends the run quietly instead of with an unhandled EPIPE.
Future<void> main(List<String> args) => runWithConsoleMarkdown(() async {
  if (!await runReflectionGenerator(args)) {
    exitCode = 1;
  }
});
