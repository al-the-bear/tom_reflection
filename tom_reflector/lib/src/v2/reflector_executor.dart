/// Tom Reflector v2 — Command executor.
///
/// Wraps the existing reflection generation logic to work with the v2
/// ToolRunner framework.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base.dart'
    show TomBuildConfig, hasTomBuildConfig;
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'package:tom_reflector/tom_reflector.dart';
import 'package:tom_reflector/src/reflection/generator/generator.dart' as gen;
import 'output_writer.dart';

const _toolKey = 'tom_reflector';

/// The entry points `--entry` / `-e` names: the parser stores one occurrence
/// as a String and a repeated option as a List, and each value may list
/// several files separated by commas.
List<String> reflectorEntryPoints(Object? value) {
  final values = switch (value) {
    null => const <String>[],
    final Iterable<Object?> list => [for (final item in list) '$item'],
    _ => ['$value'],
  };
  return [
    for (final item in values)
      for (final entry in item.split(','))
        if (entry.trim().isNotEmpty) entry.trim(),
  ];
}

// =============================================================================
// Reflector Executor
// =============================================================================

/// Default executor for the tom_reflector tool (single-command).
class ReflectorExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final entryPoints = reflectorEntryPoints(args.extraOptions['entry']);
    final barrelOverride = args.extraOptions['barrel'] as String?;
    final outputPath = args.extraOptions['output'] as String?;

    // Skip projects without tom_reflector config, unless the command line
    // names the input: then the caller chose this project.
    final namesInput = entryPoints.isNotEmpty || barrelOverride != null;
    if (!namesInput && !hasTomBuildConfig(context.path, _toolKey)) {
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

    try {
      final success = await _processProject(
        projectPath: context.path,
        executionRoot: context.executionRoot,
        entryPoints: entryPoints,
        barrelOverride: barrelOverride,
        outputPath: outputPath,
        verbose: args.verbose,
        dryRun: args.dryRun,
      );

      return success
          ? ItemResult.success(path: context.path, name: context.name)
          : ItemResult.failure(
              path: context.path,
              name: context.name,
              error: 'Reflection generation failed',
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
// Processing Logic
// =============================================================================

/// Process a single project.
Future<bool> _processProject({
  required String projectPath,
  required String executionRoot,
  List<String> entryPoints = const [],
  String? barrelOverride,
  String? outputPath,
  required bool verbose,
  bool dryRun = false,
}) async {
  // Load config from buildkit.yaml tom_reflector: section
  final buildConfig = TomBuildConfig.load(dir: projectPath, toolKey: _toolKey);
  final toolOptions = buildConfig?.toolOptions ?? {};

  // New config-based mode (entry points)
  if (entryPoints.isNotEmpty) {
    return _runNewReflect(
      projectPath: projectPath,
      entryPoints: entryPoints,
      outputPath: outputPath,
      verbose: verbose,
      dryRun: dryRun,
    );
  }

  // Barrel-based mode (from CLI or config)
  final config = TomAnalyzerConfig.fromMap(toolOptions);
  final barrel =
      barrelOverride ??
      (config.barrels.isNotEmpty ? config.barrels.first : null);

  if (barrel == null) {
    stderr.writeln('[$projectPath] Missing barrel in buildkit.yaml.');
    return false;
  }

  return _runLegacyReflect(
    projectPath: projectPath,
    barrelPath: p.isAbsolute(barrel) ? barrel : p.join(projectPath, barrel),
    config: config,
    outputPath: outputPath,
    verbose: verbose,
    executionRoot: executionRoot,
    dryRun: dryRun,
  );
}

/// New reflection generation using ReflectionConfig and MultiEntryGenerator.
Future<bool> _runNewReflect({
  required String projectPath,
  required List<String> entryPoints,
  String? outputPath,
  required bool verbose,
  bool dryRun = false,
}) async {
  final config = gen.ReflectionConfig(
    entryPoints: [
      for (final entry in entryPoints) _inProject(projectPath, entry),
    ],
    output: outputPath == null ? null : _inProject(projectPath, outputPath),
    defaults: gen.ReflectionDefaults(),
    filters: const [],
    dependencyConfig: gen.DependencyConfig(),
    coverageConfig: gen.CoverageConfig(),
  );

  final generator = gen.MultiEntryGenerator(config);
  final result = await generator.generate();

  if (!result.isSuccess) {
    stderr.writeln('Reflection generation failed:');
    for (final error in result.errors) {
      stderr.writeln('  $error');
    }
    return false;
  }

  for (final entry in result.generatedFiles.entries) {
    await writeOrPreview(entry.key, entry.value, dryRun: dryRun);
    if (verbose && !dryRun) print('  Generated: ${entry.key}');
  }
  return true;
}

/// Legacy reflection generation using ReflectionModel.
Future<bool> _runLegacyReflect({
  required String projectPath,
  required String barrelPath,
  required TomAnalyzerConfig config,
  String? outputPath,
  required bool verbose,
  required String executionRoot,
  bool dryRun = false,
}) async {
  final resolvedOutput = _resolveReflectionOutput(
    barrelPath: barrelPath,
    outputFile: outputPath == null ? null : _inProject(projectPath, outputPath),
  );

  final analyzer = TomAnalyzer();
  final analysis = await analyzer.analyzeBarrel(
    barrelPath: barrelPath,
    workspaceRoot: config.workspaceRoot ?? projectPath,
    followReExports: config.followReExports,
    followReExportPackages: config.followReExportPackages,
    skipReExports: config.skipReExports,
    // Generated outputs sit in the package: reflecting the previous output
    // makes the new one describe (and import) itself, and reflecting another
    // barrel's output makes the two never agree. A `*.r.dart` is never input.
    excludePaths: {resolvedOutput, ..._generatedOutputs(projectPath)},
  );

  final model = ReflectionModel.fromAnalysis(analysis);
  final generator = ReflectionGenerator();
  final content = generator.generate(model);

  await writeOrPreview(resolvedOutput, content, dryRun: dryRun);
  // The preview line above is the whole report under `-n`; "Generated" would
  // claim a write that did not happen.
  if (dryRun) return true;
  final displayPath = p.relative(projectPath, from: executionRoot);
  if (verbose) {
    print('  $displayPath -> $resolvedOutput');
  } else {
    print('Generated: $resolvedOutput');
  }
  return true;
}

String _resolveReflectionOutput({
  required String barrelPath,
  String? outputFile,
}) {
  if (outputFile != null && outputFile.isNotEmpty) {
    return _ensureRdartExtension(outputFile);
  }
  final defaultPath = p.setExtension(barrelPath, '.r.dart');
  return _ensureRdartExtension(defaultPath);
}

/// The project's generated reflection files (`*.r.dart`), outside
/// `.dart_tool` and `build`.
List<String> _generatedOutputs(String projectPath) {
  final root = Directory(projectPath);
  if (!root.existsSync()) return const [];
  return [
    for (final entity in root.listSync(recursive: true, followLinks: false))
      if (entity is File &&
          entity.path.endsWith('.r.dart') &&
          !p
              .split(p.relative(entity.path, from: projectPath))
              .any((part) => part == '.dart_tool' || part == 'build'))
        entity.path,
  ];
}

/// A path the command line gives, taken relative to the project it names
/// (as `--barrel` is), not to the directory the tool was started in: a scan
/// visits projects other than the working directory.
/// [path] (absolute, or relative to [projectPath]) as an absolute normalized
/// path: the analyzer refuses anything else, and the CLI passes a project path
/// such as `<project>/.` when run inside the project.
String _inProject(String projectPath, String path) => p.normalize(
  p.absolute(p.isAbsolute(path) ? path : p.join(projectPath, path)),
);

String _ensureRdartExtension(String path) {
  return path.endsWith('.r.dart') ? path : '$path.r.dart';
}

// =============================================================================
// Factory
// =============================================================================

/// Create executor map for the reflector tool.
Map<String, CommandExecutor> createReflectorExecutors() {
  return {'default': ReflectorExecutor()};
}
