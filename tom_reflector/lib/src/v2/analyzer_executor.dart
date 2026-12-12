/// Tom Analyzer v2 — Command executor.
///
/// Wraps the existing analysis logic to work with the v2 ToolRunner framework.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base.dart'
    show TomBuildConfig, hasTomBuildConfig;
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'package:tom_reflector/tom_reflector.dart';
import 'output_writer.dart';

const _toolKey = 'tom_analyzer';

// =============================================================================
// Analyzer Executor
// =============================================================================

/// Default executor for the analyzer tool (`tom_analyzer`, single-command).
class AnalyzerExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    // Skip projects without tom_analyzer config
    if (!hasTomBuildConfig(context.path, _toolKey)) {
      return ItemResult.success(path: context.path, name: context.name);
    }

    // Handle --list mode
    if (args.listOnly) {
      final relativePath = p.relative(
        context.path,
        from: context.executionRoot,
      );
      print('  $relativePath');
      return ItemResult.success(path: context.path, name: context.name);
    }

    final barrelOverride = args.extraOptions['barrel'] as String?;
    final outputPath = args.extraOptions['output'] as String?;
    final outputFormat = args.extraOptions['format'] as String?;
    final snapshot = args.extraOptions['snapshot'] == true;

    try {
      final success = await _processProject(
        projectPath: context.path,
        executionRoot: context.executionRoot,
        barrelOverride: barrelOverride,
        outputPath: outputPath,
        outputFormat: outputFormat,
        snapshot: snapshot,
        verbose: args.verbose,
        dryRun: args.dryRun,
      );

      return success
          ? ItemResult.success(path: context.path, name: context.name)
          : ItemResult.failure(
              path: context.path,
              name: context.name,
              error: 'Analysis failed',
            );
    } catch (e, stack) {
      stderr.writeln('Error processing ${context.path}: $e');
      if (args.verbose) stderr.writeln(stack);
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: '$e',
      );
    }
  }
}

/// Process a single project.
///
/// [defaultBarrel] is used as the barrel when neither [barrelOverride] nor the
/// project's `tom_analyzer:` config supplies one — letting a caller (e.g.
/// [ReflectionAnalyzerExecutor]) fall back to a package's conventional
/// `lib/<name>.dart` barrel instead of requiring per-package config.
Future<bool> _processProject({
  required String projectPath,
  required String executionRoot,
  String? barrelOverride,
  String? outputPath,
  String? outputFormat,
  String? defaultBarrel,
  bool snapshot = false,
  required bool verbose,
  bool dryRun = false,
}) async {
  // Load config from buildkit.yaml tom_analyzer: section
  final buildConfig = TomBuildConfig.load(dir: projectPath, toolKey: _toolKey);
  var config = TomAnalyzerConfig.fromMap(buildConfig?.toolOptions ?? {});

  if (barrelOverride != null) {
    config = config.applyOverrides(barrels: [barrelOverride]);
  }

  final barrel = config.barrels.isNotEmpty
      ? config.barrels.first
      : defaultBarrel;
  if (barrel == null) {
    stderr.writeln('[$projectPath] Missing barrel in buildkit.yaml.');
    return false;
  }

  config = config.applyOverrides(
    outputFile: outputPath,
    outputFormat: outputFormat,
    workspaceRoot: config.workspaceRoot ?? projectPath,
  );

  // Resolve barrel path relative to project directory
  final resolvedBarrel = p.isAbsolute(barrel)
      ? barrel
      : p.join(projectPath, barrel);

  final analyzer = TomAnalyzer();
  final analysis = await analyzer.analyzeBarrel(
    barrelPath: resolvedBarrel,
    workspaceRoot: config.workspaceRoot,
    followReExports: config.followReExports,
    followReExportPackages: config.followReExportPackages,
    skipReExports: config.skipReExports,
  );

  // The execution root is the tree the scan was launched over, which is what
  // makes a path into a sibling package portable in the output.
  // A snapshot records no tool versions, as it records no absolute path.
  final content = config.outputFormat == 'json'
      ? JsonSerializer.encode(
          analysis,
          workspaceRoot: executionRoot,
          toolVersions: !snapshot,
        )
      : YamlSerializer.encode(
          analysis,
          workspaceRoot: executionRoot,
          toolVersions: !snapshot,
        );

  if (config.outputFile != null) {
    // Creates the output's parent (e.g. `doc/`) — packages without authored
    // docs have no `doc/` dir yet, and writing would otherwise fail.
    await writeOrPreview(config.outputFile!, content, dryRun: dryRun);
    if (verbose && !dryRun) {
      final displayPath = p.relative(projectPath, from: executionRoot);
      print('  $displayPath -> ${config.outputFile}');
    }
  } else {
    stdout.writeln(content);
  }
  return true;
}

// =============================================================================
// Reflection Analyzer Executor
// =============================================================================

/// Executor for the `reflection_analyzer` tool.
///
/// Unlike [AnalyzerExecutor], this does **not** gate on a `tom_analyzer:`
/// buildkit config: it is invoked deliberately on a target package and is
/// expected to always emit a dump. When neither `--barrel` nor a
/// `tom_analyzer:` config supplies a barrel, it falls back to the package's
/// conventional `lib/<package-name>.dart`. This lets a single shared command
/// produce dumps across many packages without per-package configuration.
class ReflectionAnalyzerExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    // Only Dart projects can be analyzed; skip anything else silently.
    final dartProject = context.tryGetNature<DartProjectFolder>();
    if (dartProject == null) {
      return ItemResult.success(path: context.path, name: context.name);
    }

    // Handle --list mode
    if (args.listOnly) {
      print('  ${context.relativePath}');
      return ItemResult.success(path: context.path, name: context.name);
    }

    final barrelOverride = args.extraOptions['barrel'] as String?;
    final outputPath = args.extraOptions['output'] as String?;
    final outputFormat = args.extraOptions['format'] as String?;
    final snapshot = args.extraOptions['snapshot'] == true;

    // Conventional public barrel for a package: lib/<package-name>.dart.
    final defaultBarrel = p.join('lib', '${dartProject.projectName}.dart');

    try {
      final success = await _processProject(
        projectPath: context.path,
        executionRoot: context.executionRoot,
        barrelOverride: barrelOverride,
        outputPath: outputPath,
        outputFormat: outputFormat,
        snapshot: snapshot,
        defaultBarrel: defaultBarrel,
        verbose: args.verbose,
        dryRun: args.dryRun,
      );

      return success
          ? ItemResult.success(path: context.path, name: context.name)
          : ItemResult.failure(
              path: context.path,
              name: context.name,
              error: 'Analysis failed',
            );
    } catch (e, stack) {
      stderr.writeln('Error processing ${context.path}: $e');
      if (args.verbose) stderr.writeln(stack);
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: '$e',
      );
    }
  }
}

// =============================================================================
// Factory
// =============================================================================

/// Create executor map for the analyzer tool.
Map<String, CommandExecutor> createAnalyzerExecutors() {
  return {'default': AnalyzerExecutor()};
}

/// Create executor map for the reflection_analyzer tool.
Map<String, CommandExecutor> createReflectionAnalyzerExecutors() {
  return {'default': ReflectionAnalyzerExecutor()};
}
