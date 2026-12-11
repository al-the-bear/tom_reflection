// Copyright (c) 2024. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// The `reflectiongenerator` command line as a function: what
/// `bin/tom_reflection_generator.dart` runs.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import 'reflection_generator_executor.dart';
import 'reflection_generator_tool.dart';

/// Runs the `reflectiongenerator` command line on [args] and answers whether
/// it succeeded.
///
/// Without targets it generates what the project's configuration names
/// (`buildkit.yaml` `tom_reflection_generator:`, else `build.yaml`
/// `generate_for`); a target is a file, a directory (with `--all`) or a glob.
/// The caller runs it inside `runWithConsoleMarkdown` and sets the exit code.
Future<bool> runReflectionGenerator(List<String> args) async {
  final runner = ToolRunner(
    tool: reflectionGeneratorTool,
    executors: <String, CommandExecutor>{
      'default': ReflectionGeneratorExecutor(),
    },
  );
  final result = await runner.run(args);
  return result.success;
}
