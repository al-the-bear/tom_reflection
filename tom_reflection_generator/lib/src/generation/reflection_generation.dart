// Copyright (c) 2024. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// Shared reflection-generation pipeline.
///
/// This is the single implementation of the "generate `.reflection.dart` for a
/// set of targets rooted at a project" flow. The command line's executor
/// (`lib/src/v2/reflection_generator_executor.dart`, standalone and nested
/// under buildkit) calls into this module, so there is exactly one copy of the
/// summary-cache → resolver → collect → process pipeline.
library;

import 'dart:convert' show jsonDecode, jsonEncode, utf8;
import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/src/dart/element/element.dart' show LibraryElementImpl;
import 'package:crypto/crypto.dart' show Digest, sha256;
import 'package:glob/glob.dart';
import 'package:glob/list_local_fs.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base.dart' show PubCacheIntegrity;
// runSummaryCacheStage is re-exported by this package's summary.dart
// (which itself re-exports `package:tom_analyzer_shared`).
import 'package:tom_reflection_generator/src/timing/generation_timings.dart';
import 'package:tom_reflection_generator/src/version.versioner.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';
import 'package:yaml/yaml.dart';

/// Options controlling a reflection-generation run.
class ReflectionGenerationOptions {
  const ReflectionGenerationOptions({
    this.packageName = 'tom_reflection',
    this.outputExtension = '.reflection.dart',
    this.useAllCapabilities = false,
    this.allMode = false,
    this.verbose = false,
    this.noCache = false,
    this.rebuildCache = false,
    this.showCacheStatus = false,
    this.cacheOnlyPackages = const [],
    this.checkOnly = false,
    this.dryRun = false,
    this.timings = false,
    this.pubCachePath,
    this.segment = false,
    this.link = true,
    this.force = false,
    this.hostedPackagesForTesting = const {},
  });

  /// Reflection package name whose annotations trigger generation.
  final String packageName;

  /// Output file extension (default `.reflection.dart`).
  final String outputExtension;

  /// Use all capabilities instead of those declared on the reflector class.
  final bool useAllCapabilities;

  /// Process directory targets recursively (the CLI `--all` flag).
  final bool allMode;

  /// Print detailed progress information.
  final bool verbose;

  /// Disable summary caching for dependencies.
  final bool noCache;

  /// Force regeneration of all cached summaries.
  final bool rebuildCache;

  /// Only display cache status, then stop without generating.
  final bool showCacheStatus;

  /// Restrict summary caching to specific package(s).
  final List<String> cacheOnlyPackages;

  /// Compare against the committed output instead of overwriting it.
  ///
  /// Everything up to the final write is identical to an ordinary run — the
  /// same resolver, the same generator, the same source string. Only the last
  /// step differs: the string is compared with what is on disk rather than
  /// replacing it, and any difference fails the run.
  ///
  /// This is the guard against a generated file that no longer matches its
  /// source. That drift is invisible to every other signal: a stale type index
  /// leaves `dart analyze` clean and the suites green, because it is metadata
  /// the tests never read. Costly — a check run is a full generation run — but
  /// it is the only thing that actually answers the question.
  final bool checkOnly;

  /// Report what a generation would write, and write nothing (the CLI `-n`).
  ///
  /// Like [checkOnly] it runs the whole pipeline and compares the result with
  /// what is on disk; unlike it, a difference is not a failure. A preview is an
  /// answer to "what would this do", not a verdict, so the run succeeds and
  /// lists each output it would create or update. [checkOnly] wins when both
  /// are set. The analyzer summary cache is a tool cache under `.dart_tool/`
  /// and is still maintained; no project file is touched.
  final bool dryRun;

  /// Print a timing breakdown after the run (the CLI `--timings`): the time
  /// per phase, the mirror-generation time per origin of the mirrored element
  /// (own package, path package, hosted package, SDK), and how often the
  /// generator resolved a library or looked up a declaration. Measuring only:
  /// the generated source is the same with and without it.
  final bool timings;

  /// The pub cache the pre-flight checks the lock against. Null means pub's
  /// own default (`PUB_CACHE`, else the platform location); tests point it at
  /// a fixture.
  final String? pubCachePath;

  /// Also generate the package's reflection segment
  /// (`lib/src/<package>.reflection_segment.dart`) and its manifest: the
  /// project opts in with `reflection_segment: true` in its `build.yaml`
  /// builder options or its `buildkit.yaml` `tom_reflection_generator:`
  /// section. See [processReflectionSegment].
  final bool segment;

  /// Link a program's seed against the reflection segments of the packages
  /// it reaches (the default): the seed then holds only what no segment
  /// holds, and registers the segments. False (the CLI `--no-link`)
  /// generates the whole program, as without segments.
  final bool link;

  /// Rewrite every output, also one whose code is unchanged, and stamp a
  /// segment's manifest with this generator's version (the CLI `--force`,
  /// tom_build_base's global, forwarded by buildkit). Without it a run that
  /// has nothing to change writes nothing. A check ([checkOnly]) ignores it:
  /// a segment whose code is the same is current there, forced or not.
  final bool force;

  /// Packages to treat as if they came from the pub cache: a stale segment
  /// of one is left out rather than regenerated. For tests; real hosted
  /// packages are recognised from the lock.
  final Set<String> hostedPackagesForTesting;
}

/// Per-file result of [processReflectionFile].
///
/// A crash during resolution/generation is a distinct outcome from a benign
/// skip: it MUST be surfaced loudly and MUST fail the run. Collapsing the two
/// (the historical behaviour) let a poisoned analyzer summary produce a
/// "succeeded — 0 generated, 1 skipped" run that regenerated nothing and left
/// a stale `.reflection.dart` in place.
enum ReflectionFileOutcome {
  /// An output `.reflection.dart` file was written.
  generated,

  /// The file was resolved but legitimately has nothing to generate (does not
  /// use the reflection package, has no `main()` entry point, or resolved to a
  /// non-library result). A benign skip.
  skipped,

  /// Resolution or generation threw. A hard failure — the run must exit
  /// non-zero and must not be reported as succeeded.
  failed,

  /// Check mode only: the committed output matches what would be generated.
  upToDate,

  /// Check mode only: the committed output differs from what would be
  /// generated, or is missing entirely. The source and its generated
  /// counterpart have diverged; the run must exit non-zero.
  stale,

  /// Dry-run only: a generation would create or rewrite this output. Nothing
  /// was written, and it is not a failure.
  wouldWrite,
}

/// Writes [generatedSource] to [outputPath], or in check mode compares the two.
///
/// This is the single point where generating and checking diverge, which is why
/// it is a named function rather than an `if` inside [processReflectionFile]:
/// everything before it — resolver, capabilities, generator — is shared by
/// construction, so a check cannot drift from the generation it is checking.
///
/// Comparison is exact. A benign formatting difference would be reported as
/// drift, which sounds harsh but converges: the remedy is to regenerate, and
/// once regenerated the bytes agree permanently. The alternative — normalising
/// before comparing — would have to guess which differences are benign, and
/// guessing wrong in that direction hides the very defect this exists to catch.
///
/// A missing output counts as [ReflectionFileOutcome.stale]. A source that
/// should have a generated counterpart and does not is drift, and the remedy is
/// the same: run the generator.
///
/// Generating, an output whose bytes are already what would be written is not
/// written ([ReflectionFileOutcome.upToDate]); [force] writes it anyway.
///
/// With [dryRun] (and not [checkOnly]) the comparison is made the same way but
/// reported as a preview: `Would create` / `Would update` and
/// [ReflectionFileOutcome.wouldWrite], or [ReflectionFileOutcome.upToDate].
///
/// [quiet] (with [checkOnly]) compares without reporting: for a comparison
/// that decides what to do rather than one whose answer is the run's verdict.
ReflectionFileOutcome applyGeneratedOutput({
  required String outputPath,
  required String generatedSource,
  required bool checkOnly,
  bool dryRun = false,
  bool force = false,
  bool quiet = false,
}) {
  final output = File(outputPath);

  if (dryRun && !checkOnly) {
    if (!output.existsSync()) {
      print('  Would create: $outputPath');
      return ReflectionFileOutcome.wouldWrite;
    }
    if (output.readAsStringSync() == generatedSource) {
      return ReflectionFileOutcome.upToDate;
    }
    print('  Would update: $outputPath');
    return ReflectionFileOutcome.wouldWrite;
  }

  if (!checkOnly) {
    // Nothing to change, nothing written: the file keeps its bytes and its
    // modification time, unless the run is forced.
    if (!force &&
        output.existsSync() &&
        output.readAsStringSync() == generatedSource) {
      return ReflectionFileOutcome.upToDate;
    }
    output.writeAsStringSync(generatedSource);
    print('  Generated: $outputPath');
    return ReflectionFileOutcome.generated;
  }

  if (!output.existsSync()) {
    if (!quiet) stderr.writeln('  STALE (missing): $outputPath');
    return ReflectionFileOutcome.stale;
  }

  if (output.readAsStringSync() == generatedSource) {
    return ReflectionFileOutcome.upToDate;
  }

  if (!quiet) stderr.writeln('  STALE (differs): $outputPath');
  return ReflectionFileOutcome.stale;
}

/// Outcome of a reflection-generation run.
class ReflectionGenerationResult {
  const ReflectionGenerationResult({
    required this.processedCount,
    required this.skippedCount,
    this.failedCount = 0,
    this.upToDateCount = 0,
    this.staleCount = 0,
    this.staleFiles = const [],
    this.wouldWriteFiles = const [],
    this.pubCacheReport,
    this.cacheStatusShown = false,
    this.noFilesMatched = false,
    this.severeCount = 0,
    this.missingTargets = const [],
    this.segmentUndeclaredImports = const {},
  });

  /// Number of files for which reflection was generated.
  final int processedCount;

  /// Number of files that were resolved but benignly skipped (no reflection
  /// usage, no entry point, or a non-library result).
  final int skippedCount;

  /// Number of files whose resolution or generation crashed. These are hard
  /// failures, never benign skips.
  final int failedCount;

  /// Check mode: number of files whose committed output already matches.
  final int upToDateCount;

  /// Check mode: number of files whose committed output differs or is missing.
  final int staleCount;

  /// Check mode: the project-relative paths behind [staleCount], with `/` as
  /// separator on every platform.
  ///
  /// Carried rather than merely counted because the count alone does not tell
  /// anyone what to regenerate, and the whole point of the check is to name the
  /// file that drifted.
  final List<String> staleFiles;

  /// Dry-run only: the outputs a generation would create or update, relative
  /// to the project root, with `/` as separator on every platform.
  final List<String> wouldWriteFiles;

  /// True when the run only displayed cache status and generated nothing.
  final bool cacheStatusShown;

  /// True when no input files matched the supplied targets.
  final bool noFilesMatched;

  /// Number of SEVERE diagnostics the generator emitted during the run.
  ///
  /// A severe means the generator met something it could not render and left it
  /// out — the mirror is knowingly incomplete even though the file was written.
  /// The count does not fail the run on its own, but it is the difference
  /// between "succeeded" and "succeeded, with N things missing".
  final int severeCount;

  /// Whether any target file failed to resolve or generate. When true the run
  /// must be treated as failed (non-zero exit).
  bool get hasFailures => failedCount > 0;

  /// The pub-cache pre-flight's report, when the project's lock names a
  /// package the cache cannot supply. Nothing was generated.
  final String? pubCacheReport;

  bool get hasPubCacheProblem => pubCacheReport != null;

  /// Whether any committed output has drifted from its source (check mode).
  ///
  /// Independent of [hasFailures]: a crash and a stale output are different
  /// faults with different remedies, and a run can produce both.
  bool get hasStaleOutputs => staleCount > 0;

  /// The targets, as given, that are neither a glob nor an existing file or
  /// directory. Nothing was generated: the run stops before any analysis, so
  /// a mistyped target (or a command such as `build`, which this tool does
  /// not have) fails instead of reading as a successful run.
  final List<String> missingTargets;

  bool get hasMissingTargets => missingTargets.isNotEmpty;

  /// The packages the package's reflection segment imports without declaring
  /// them under `dependencies:`, each with the libraries imported from it
  /// ([undeclaredSegmentImports]). Reported as a warning; the run does not
  /// fail, but `dart pub publish` would refuse the package.
  final Map<String, List<String>> segmentUndeclaredImports;
}

/// Runs the full reflection-generation pipeline for [targets] (files,
/// directories, or glob patterns) rooted at [projectRoot].
///
/// Handles the summary-cache stage, resolver lifecycle, target collection and
/// per-file generation. The resolver is always disposed before returning.
///
/// With [ReflectionGenerationOptions.timings] the run is measured and the
/// breakdown printed after it ([GenerationTimings]).
Future<ReflectionGenerationResult> generateReflection({
  required String projectRoot,
  required List<String> targets,
  ReflectionGenerationOptions options = const ReflectionGenerationOptions(),
}) async {
  if (!options.timings) {
    return _generateReflection(projectRoot, targets, options);
  }
  final timings = GenerationTimings.forProject(p.normalize(projectRoot));
  final result = await timings.run(
    () => _generateReflection(projectRoot, targets, options),
  );
  print(timings.report());
  return result;
}

/// [generateReflection] without the timing set-up.
Future<ReflectionGenerationResult> _generateReflection(
  String projectRoot,
  List<String> targets,
  ReflectionGenerationOptions options,
) async {
  final root = p.normalize(projectRoot);

  if (options.verbose) {
    print('Project root: $root');
  }

  // The generator reports "met something I cannot render, leaving it out"
  // through `package:logging`. Nothing subscribed to that logger, so those
  // reports went nowhere: a run could drop a constructor's default value and
  // still print "succeeded" and exit 0. Subscribing here is what makes such a
  // degradation visible at the moment it happens rather than months later, as
  // an unexplained diff in a committed mirror.
  // Counted by message: the generator meets the same unsupported construct once
  // per element that uses it, so a single cause can account for thousands of
  // records. Printing each distinct message once keeps the report readable
  // while the total still says how much was dropped.
  final severeCounts = <String, int>{};
  final logSubscription = Logger.root.onRecord
      .where((record) => record.level >= Level.SEVERE)
      .listen((record) {
        severeCounts.update(
          record.message,
          (count) => count + 1,
          ifAbsent: () {
            stderr.writeln('  SEVERE: ${record.message}');
            return 1;
          },
        );
      });
  int severeTotal() => severeCounts.values.fold(0, (sum, n) => sum + n);

  // SCF14: pub-cache pre-flight, before anything reads a dependency's sources —
  // the summary stage below does, and the resolver after it. A locked package
  // the cache cannot supply produces NO resolution error (the lock is
  // satisfiable, so `dart pub get` reports success); the analyzer reports
  // `Undefined name` at each use and the generator, which reads resolved
  // element models to decide what a type exposes, would emit a smaller
  // capability set rather than an error. Naming the package is the fix.
  // `--show-cache-status` is info-only and is left alone.
  if (!options.showCacheStatus) {
    final report = timedPhaseSync(
      TimingPhase.pubCachePreflight,
      () => PubCacheIntegrity.preflight(
        projectPath: root,
        pubCachePath: options.pubCachePath,
      ),
    );
    if (report != null) {
      stderr.writeln(report);
      await logSubscription.cancel();
      return ReflectionGenerationResult(
        processedCount: 0,
        skippedCount: 0,
        pubCacheReport: report,
      );
    }
  }

  // The targets are collected before the resolver exists because the
  // resolver has to be told about them: see `targetFiles` on
  // `StandaloneLibraryResolver.create` — a target the analysis options exclude
  // is otherwise in no analysis context. And before the summary stage, so a
  // target that names nothing fails before the run spends time on it.
  final missingTargets = <String>[];
  final filesToProcess = timedPhaseSync(
    TimingPhase.targetCollection,
    () => collectTargetFiles(
      projectRoot: root,
      targets: targets,
      allMode: options.allMode,
      verbose: options.verbose,
      notFound: missingTargets,
    ),
  );
  if (missingTargets.isNotEmpty && !options.showCacheStatus) {
    for (final target in missingTargets) {
      stderr.writeln('Target not found: $target');
    }
    stderr.writeln(
      'A target is a file, a directory (with --all) or a glob. Without '
      'targets the generator takes those its configuration names '
      '(buildkit.yaml tom_reflection_generator: or build.yaml generate_for).',
    );
    await logSubscription.cancel();
    return ReflectionGenerationResult(
      processedCount: 0,
      skippedCount: 0,
      missingTargets: missingTargets,
    );
  }

  // Summary caching stage.
  List<String>? summaryPaths;
  String? sdkSummaryPath;
  if (!options.noCache) {
    final cacheResult = await timedPhase(
      TimingPhase.summaryCacheStage,
      () => runSummaryCacheStage(
        root,
        verbose: options.verbose,
        rebuildCache: options.rebuildCache,
        showCacheStatus: options.showCacheStatus,
        cacheOnlyPackages: options.cacheOnlyPackages,
        log: _summaryStageLog(),
        // Path dependencies too, keyed by the content of their sources: an
        // edited dependency gets a new bundle, so the first run after the
        // edit reads it from its new sources.
        cachePathDependencies: true,
      ),
    );
    summaryPaths = cacheResult?.summaryPaths;
    sdkSummaryPath = cacheResult?.sdkSummaryPath;
    if (options.showCacheStatus) {
      // --show-cache-status is info-only; nothing else to do.
      await logSubscription.cancel();
      return const ReflectionGenerationResult(
        processedCount: 0,
        skippedCount: 0,
        cacheStatusShown: true,
      );
    }
  }

  final segmentSources = options.segment
      ? segmentSourceFiles(root)
      : const <String>[];

  // Create the standalone resolver.
  final resolver = await timedPhase(
    TimingPhase.analysisContextCreation,
    () => StandaloneLibraryResolver.create(
      root,
      librarySummaryPaths: summaryPaths,
      sdkSummaryPath: sdkSummaryPath,
      targetFiles: {...filesToProcess, ...segmentSources},
    ),
  );

  try {
    if (filesToProcess.isEmpty && !options.segment) {
      return const ReflectionGenerationResult(
        processedCount: 0,
        skippedCount: 0,
        noFilesMatched: true,
      );
    }

    // Only diagnostics raised while processing targets belong to the run's
    // report; anything the cache stage logged above is its own concern.
    severeCounts.clear();

    var processedCount = 0;
    var skippedCount = 0;
    var failedCount = 0;
    var upToDateCount = 0;
    final failedFiles = <String>[];
    final staleFiles = <String>[];
    final wouldWriteFiles = <String>[];
    final dryRun = options.dryRun && !options.checkOnly;

    // Build-runner-style progress so a run is observable even in non-verbose
    // mode (e.g. when nested under buildkit, where this tool's stdout is the
    // only signal the user sees).
    final total = filesToProcess.length + (options.segment ? 1 : 0);
    final stopwatch = Stopwatch()..start();
    print(
      options.checkOnly
          ? 'Checking reflection for $total target(s)...'
          : dryRun
          ? '[DRY RUN] Previewing reflection for $total target(s)...'
          : 'Generating reflection for $total target(s)...',
    );

    final linkSession = options.link ? SegmentLinkSession(root, options) : null;
    var index = 0;
    for (final filePath in filesToProcess) {
      index++;
      if (total > 1) {
        print('  [$index/$total] ${_projectRelative(filePath, root)}');
      }
      final outcome = await processReflectionFile(
        filePath,
        root,
        resolver,
        options.verbose,
        options.packageName,
        options.outputExtension,
        useAllCapabilities: options.useAllCapabilities,
        checkOnly: options.checkOnly,
        dryRun: dryRun,
        force: options.force,
        linkSession: linkSession,
      );
      switch (outcome) {
        case ReflectionFileOutcome.generated:
          processedCount++;
        case ReflectionFileOutcome.skipped:
          skippedCount++;
        case ReflectionFileOutcome.failed:
          failedCount++;
          failedFiles.add(_projectRelative(filePath, root));
        case ReflectionFileOutcome.upToDate:
          upToDateCount++;
        case ReflectionFileOutcome.stale:
          staleFiles.add(
            _projectRelative(_outputPathOf(filePath, options), root),
          );
        case ReflectionFileOutcome.wouldWrite:
          wouldWriteFiles.add(
            _projectRelative(_outputPathOf(filePath, options), root),
          );
      }
    }

    // Segments a check found stale: the run fails, naming them.
    staleFiles.addAll(
      linkSession?.staleSegmentFiles.map(
            (path) => _projectRelative(path, root),
          ) ??
          const [],
    );

    // Segments the linker wrote while linking the seeds: files of this run,
    // each counted once (reflection openrefl2).
    final linkedWrites = linkSession?.regeneratedSegments ?? const <String>{};
    processedCount += linkedWrites.length;

    var segmentUndeclaredImports = const <String, List<String>>{};
    if (options.segment) {
      index++;
      if (total > 1) print('  [$index/$total] reflection segment');
      final segment = await processReflectionSegment(
        root,
        resolver,
        verbose: options.verbose,
        reflectionPackageName: options.packageName,
        checkOnly: options.checkOnly,
        dryRun: dryRun,
        force: options.force,
      );
      segmentUndeclaredImports = segment.undeclaredImports;
      // The linker may have written this package's own segment already: it
      // is counted there, not again as generated or as unchanged.
      final writtenByLinker = linkedWrites.contains(_getPackageName(root));
      switch (segment.outcome) {
        case ReflectionFileOutcome.generated:
          if (!writtenByLinker) processedCount++;
        case ReflectionFileOutcome.skipped:
          skippedCount++;
        case ReflectionFileOutcome.failed:
          failedCount++;
          failedFiles.add('reflection segment of ${p.basename(root)}');
        case ReflectionFileOutcome.upToDate:
          if (!writtenByLinker) upToDateCount++;
        case ReflectionFileOutcome.stale:
          staleFiles.addAll(
            segment.paths.map((path) => _projectRelative(path, root)),
          );
        case ReflectionFileOutcome.wouldWrite:
          wouldWriteFiles.addAll(
            segment.paths.map((path) => _projectRelative(path, root)),
          );
      }
    }

    stopwatch.stop();
    final elapsed = _formatElapsed(stopwatch.elapsed);
    final verb = options.checkOnly ? 'check' : 'generation';

    if (failedCount > 0) {
      // A crash on an explicit target must be loud and must fail the run —
      // never reported as "succeeded". Write to stderr so it stands out even
      // when this tool is nested under another builder.
      stderr.writeln(
        'Reflection $verb FAILED after $elapsed — '
        '$processedCount generated, $skippedCount skipped, '
        '$failedCount failed.',
      );
      for (final failed in failedFiles) {
        stderr.writeln('  FAILED: $failed');
      }
    }

    if (staleFiles.isNotEmpty) {
      stderr.writeln(
        'Reflection check FAILED after $elapsed — '
        '${staleFiles.length} generated file(s) no longer match their '
        'source, $upToDateCount up to date, $skippedCount skipped.',
      );
      for (final stale in staleFiles) {
        stderr.writeln('  STALE: $stale');
      }
      // The remedy is one command, and naming it here saves the reader working
      // out that a *check* failure is repaired by an ordinary *generate* run.
      stderr.writeln(
        'Regenerate with `buildkit :reflectiongenerator` in the project (or '
        '`reflectiongenerator` there) and commit the result.',
      );
    } else if (failedCount == 0) {
      // The severe count rides on the success line rather than replacing it:
      // the files were written, and saying otherwise would be false — but a
      // reader must not have to diff the output to learn that parts of it were
      // dropped.
      final incomplete = severeCounts.isEmpty
          ? ''
          : ', ${severeTotal()} SEVERE diagnostic(s) in '
                '${severeCounts.length} distinct case(s) — '
                'the generated mirror is incomplete';
      print(
        options.checkOnly
            ? 'Reflection check succeeded after $elapsed — '
                  '$upToDateCount up to date, $skippedCount skipped$incomplete.'
            : dryRun
            ? '[DRY RUN] Reflection preview after $elapsed — would write '
                  '${wouldWriteFiles.length}, $upToDateCount unchanged, '
                  '$skippedCount skipped$incomplete. Nothing was written.'
            : 'Reflection generation succeeded after $elapsed — '
                  '$processedCount generated, $upToDateCount unchanged, '
                  '$skippedCount skipped$incomplete.',
      );
    }

    return ReflectionGenerationResult(
      processedCount: processedCount,
      skippedCount: skippedCount,
      failedCount: failedCount,
      upToDateCount: upToDateCount,
      staleCount: staleFiles.length,
      staleFiles: staleFiles,
      wouldWriteFiles: wouldWriteFiles,
      severeCount: severeTotal(),
      segmentUndeclaredImports: segmentUndeclaredImports,
    );
  } finally {
    resolver.dispose();
    await logSubscription.cancel();
  }
}

/// The summary cache stage's log when timings are on, else null (the stage
/// then prints, as always).
///
/// The stage resolves the project's dependencies first and reports
/// `Found N dependencies` when that is done. That line is the only boundary
/// between the two visible from outside the stage, so the time up to it is
/// recorded as [TimingPhase.dependencyResolution], nested in the stage.
void Function(String message)? _summaryStageLog() {
  final timings = GenerationTimings.current;
  if (timings == null) return null;
  final sinceStageStart = Stopwatch()..start();
  var resolutionRecorded = false;
  return (message) {
    if (!resolutionRecorded && message.startsWith('Found ')) {
      resolutionRecorded = true;
      timings.recordNestedPhase(
        TimingPhase.dependencyResolution,
        sinceStageStart.elapsedMicroseconds,
      );
    }
    print(message);
  };
}

/// Collects the set of `.dart` files to process from [targets].
///
/// Each target may be a glob pattern, a directory (processed recursively only
/// when [allMode] is set), or an individual file. Generated outputs
/// (`.reflection.dart`, `.g.dart`) are always excluded.
///
/// A target that is neither a glob nor an existing file or directory names
/// nothing: it is added to [notFound] when given, else reported as a warning.
Set<String> collectTargetFiles({
  required String projectRoot,
  required List<String> targets,
  bool allMode = false,
  bool verbose = false,
  List<String>? notFound,
}) {
  final filesToProcess = <String>{};

  for (final target in targets) {
    if (isGlobPattern(target)) {
      if (verbose) {
        print('Matching glob pattern: $target');
      }
      final glob = Glob(target);
      final matches = glob.listSync(root: projectRoot);

      for (final entity in matches) {
        if (entity is File && _isGeneratableDart(entity.path)) {
          filesToProcess.add(p.normalize(entity.path));
        }
      }
    } else {
      final normalizedTarget = p.normalize(
        p.isAbsolute(target) ? target : p.join(Directory.current.path, target),
      );

      if (FileSystemEntity.isDirectorySync(normalizedTarget)) {
        if (allMode) {
          collectDartFilesFromDirectory(normalizedTarget, filesToProcess);
        } else {
          print(
            'Warning: $target is a directory. Use --all to process '
            'directories recursively, or use a glob pattern.',
          );
        }
      } else if (FileSystemEntity.isFileSync(normalizedTarget)) {
        if (_isGeneratableDart(normalizedTarget)) {
          filesToProcess.add(normalizedTarget);
        }
      } else if (notFound != null) {
        notFound.add(target);
      } else {
        print('Warning: Target not found: $target');
      }
    }
  }

  return filesToProcess;
}

/// Formats [elapsed] as a compact, build-runner-style duration string
/// (e.g. `0.3s`, `12.7s`, `1m 4s`).
String _formatElapsed(Duration elapsed) {
  final totalMs = elapsed.inMilliseconds;
  if (totalMs < 60000) {
    return '${(totalMs / 1000).toStringAsFixed(1)}s';
  }
  final minutes = elapsed.inMinutes;
  final seconds = elapsed.inSeconds - minutes * 60;
  return '${minutes}m ${seconds}s';
}

/// Whether [path] is a `.dart` file that is itself an eligible input (i.e. not
/// a generated reflection or build_runner output).
bool _isGeneratableDart(String path) {
  return path.endsWith('.dart') &&
      !path.endsWith('.reflection.dart') &&
      !path.endsWith('.g.dart');
}

/// Returns true if [s] looks like a glob pattern.
bool isGlobPattern(String s) {
  return s.contains('*') ||
      s.contains('?') ||
      s.contains('[') ||
      s.contains('{');
}

/// Recursively collects all eligible `.dart` files under [dirPath] into [files].
void collectDartFilesFromDirectory(String dirPath, Set<String> files) {
  final dir = Directory(dirPath);
  if (!dir.existsSync()) return;

  for (final entity in dir.listSync(recursive: true)) {
    if (entity is File && _isGeneratableDart(entity.path)) {
      files.add(p.normalize(entity.path));
    }
  }
}

/// Generates reflection for a single [filePath].
///
/// Returns [ReflectionFileOutcome.generated] when an output file was written,
/// [ReflectionFileOutcome.skipped] when the file legitimately has nothing to
/// generate (does not use reflection, has no entry point, or resolves to a
/// non-library result), and [ReflectionFileOutcome.failed] when resolution or
/// generation *threw*. A thrown exception is a hard failure — it is reported
/// prominently and never collapsed into a benign skip.
///
/// With [checkOnly] the generated source is compared against the committed
/// output instead of replacing it, yielding [ReflectionFileOutcome.upToDate] or
/// [ReflectionFileOutcome.stale]. See [applyGeneratedOutput].
Future<ReflectionFileOutcome> processReflectionFile(
  String filePath,
  String projectRoot,
  LibraryResolver resolver,
  bool verbose,
  String packageName,
  String outputExtension, {
  bool useAllCapabilities = false,
  bool checkOnly = false,
  bool dryRun = false,
  bool force = false,
  SegmentLinkSession? linkSession,
}) async {
  if (verbose) {
    print('Analyzing: $filePath');
  }

  try {
    // Resolve the library.
    final library = await timedPhase(
      TimingPhase.entryPointResolution,
      () => resolver.resolveFile(filePath),
    );
    if (library == null) {
      if (verbose) {
        print('  Skipped: Could not resolve library');
      }
      return ReflectionFileOutcome.skipped;
    }

    // Get only the libraries transitively imported by the entry point
    // (excludes test files that aren't imported by the entry point).
    final visibleLibraries = await timedPhase(
      TimingPhase.visibleLibraries,
      () => _getTransitiveLibraries(library),
    );

    // Check if the file uses reflection. The libraries the entry point reaches
    // answer it in the usual case without a cost: they are part of what
    // [_usesReflection] scans, so finding the package among them is the same
    // answer. Only when they do not name it does the full scan run — it
    // resolves every library of the analysis context (about a second for a
    // tom_core sample, every run).
    final usesReflection =
        visibleLibraries.any((lib) => lib.identifier.contains(packageName)) ||
        await timedPhase(
          TimingPhase.reflectionUseCheck,
          () => _usesReflection(library, resolver, packageName),
        );
    if (!usesReflection) {
      if (verbose) {
        print('  Skipped: Does not use @$packageName');
      }
      return ReflectionFileOutcome.skipped;
    }

    // Check if it has a main function (entry point).
    if (library.entryPoint == null) {
      if (verbose) {
        print('  Skipped: No main() entry point');
      }
      return ReflectionFileOutcome.skipped;
    }

    // Generate the reflection code.
    final projectPackageName = _getPackageName(projectRoot);
    final inputId = FileId.forFile(
      projectPackageName,
      filePath,
      packageRoot: projectRoot,
    );
    final outputId = inputId.changeExtension(outputExtension);

    // Build the mirror library with the specified reflection package name.
    // By default, use capabilities from reflector unless useAllCapabilities set.
    GeneratorImplementation builder() => GeneratorImplementation(
      reflectionPackageName: packageName,
      useAllCapabilities: useAllCapabilities,
    );
    String? linkedSource;
    if (linkSession != null) {
      linkedSource = await linkSession.linkedSeed(
        builder,
        resolver,
        inputId,
        outputId,
        library,
        visibleLibraries.cast<LibraryElementImpl>(),
        seedName: '$projectPackageName:${inputId.path}',
      );
    }
    final generatedSource =
        linkedSource ??
        await builder().buildMirrorLibrary(
          resolver,
          inputId,
          outputId,
          library,
          visibleLibraries.cast(),
          true, // formatted
          [], // no suppressed warnings
        );

    // Write the output file, or in check mode compare against it.
    // Only the extension: a `.dart` elsewhere in the path stays.
    final outputPath = '${p.withoutExtension(filePath)}$outputExtension';
    return timedPhaseSync<ReflectionFileOutcome>(
      TimingPhase.outputWrite,
      () => applyGeneratedOutput(
        outputPath: outputPath,
        generatedSource: generatedSource,
        checkOnly: checkOnly,
        dryRun: dryRun,
        force: force,
      ),
    );
  } catch (e, st) {
    // A crash here (e.g. a corrupt analyzer summary in the cache throwing
    // RangeError) is a hard failure, not a skip. Report it prominently on
    // stderr and signal failure so the run exits non-zero.
    stderr.writeln('  FAILED to process $filePath: $e');
    if (verbose) {
      stderr.writeln('  Stack: $st');
    }
    return ReflectionFileOutcome.failed;
  }
}

/// Finds the nearest enclosing project root (directory containing a
/// `pubspec.yaml`) starting from [startPath]. Returns null if none is found.
String? findProjectRoot(String startPath) {
  var current = p.isAbsolute(startPath)
      ? startPath
      : p.join(Directory.current.path, startPath);

  if (FileSystemEntity.isFileSync(current)) {
    current = p.dirname(current);
  }

  while (current != p.dirname(current)) {
    if (File(p.join(current, 'pubspec.yaml')).existsSync()) {
      return current;
    }
    current = p.dirname(current);
  }

  return null;
}

/// Extracts `generate_for` patterns from a parsed `build.yaml` [yaml].
///
/// Looks under `targets.<target>.builders.<reflection builder>.generate_for`
/// and also accepts a top-level `generate_for` shorthand.
List<String> extractGenerateForPatterns(YamlMap yaml, {bool verbose = false}) {
  final patterns = <String>[];

  final targets = yaml['targets'] as YamlMap?;
  if (targets != null) {
    for (final targetEntry in targets.entries) {
      final targetConfig = targetEntry.value as YamlMap?;
      if (targetConfig == null) continue;

      final builders = targetConfig['builders'] as YamlMap?;
      if (builders == null) continue;

      // Look for reflection_generator or any builder with generate_for.
      for (final builderEntry in builders.entries) {
        final builderName = builderEntry.key as String;
        final builderConfig = builderEntry.value as YamlMap?;
        if (builderConfig == null) continue;

        // Check if this is a reflection-related builder.
        if (builderName.contains('reflection') ||
            builderName == r'$default' ||
            builders.length == 1) {
          final generateFor = builderConfig['generate_for'];
          if (generateFor is YamlList) {
            for (final pattern in generateFor) {
              if (pattern is String) patterns.add(pattern);
            }
          } else if (generateFor is String) {
            patterns.add(generateFor);
          }
        }
      }
    }
  }

  // Also check for top-level generate_for (simplified format).
  final topLevelGenerateFor = yaml['generate_for'];
  if (topLevelGenerateFor is YamlList) {
    for (final pattern in topLevelGenerateFor) {
      if (pattern is String) patterns.add(pattern);
    }
  } else if (topLevelGenerateFor is String) {
    patterns.add(topLevelGenerateFor);
  }

  return patterns;
}

/// Extracts builder `options` from a parsed `build.yaml` [yaml].
Map<String, dynamic> extractBuilderOptions(YamlMap yaml) {
  final options = <String, dynamic>{};

  final targets = yaml['targets'] as YamlMap?;
  if (targets == null) return options;

  for (final targetEntry in targets.entries) {
    final targetConfig = targetEntry.value as YamlMap?;
    if (targetConfig == null) continue;

    final builders = targetConfig['builders'] as YamlMap?;
    if (builders == null) continue;

    for (final builderEntry in builders.entries) {
      final builderConfig = builderEntry.value as YamlMap?;
      if (builderConfig == null) continue;

      final builderOptions = builderConfig['options'] as YamlMap?;
      if (builderOptions != null) {
        for (final optEntry in builderOptions.entries) {
          options[optEntry.key as String] = optEntry.value;
        }
      }
    }
  }

  return options;
}

/// Links a run's seeds against the reflection segments of the packages they
/// reach (`ReflectionGenerationOptions.link`).
///
/// For a seed it finds the segment manifest of every package in the
/// program's dependency closure (the packages of the libraries it reaches,
/// at any depth), checks each fingerprint, and has the generator emit only
/// what no segment holds. A stale segment of a path package is regenerated in
/// place first (in check mode it is reported instead, and the seed is
/// checked as the generation run would write it); a stale segment of a
/// package from the pub cache is left out with a warning, and its classes go
/// into the seed. One session serves one run: each package is read, checked
/// and regenerated at most once.
class SegmentLinkSession {
  SegmentLinkSession(this.projectRoot, this.options);

  final String projectRoot;
  final ReflectionGenerationOptions options;

  /// The segment files a check found stale (segment and manifest).
  final List<String> staleSegmentFiles = [];

  /// The packages whose segment this session wrote while linking (a stale
  /// path segment it regenerated): files the run wrote, counted in its
  /// summary like the seeds and the package's own segment.
  final Set<String> regeneratedSegments = {};

  /// Each package's link once read and checked; null when it has no usable
  /// segment.
  final Map<String, SegmentLink?> _links = {};

  Map<String, String>? _packageRoots;
  Map<String, String>? _packageSources;

  /// The seed of [library] linked against the segments it reaches, or null
  /// when there is nothing to link (the caller generates the whole program).
  Future<String?> linkedSeed(
    GeneratorImplementation Function() builder,
    LibraryResolver resolver,
    FileId inputId,
    FileId outputId,
    LibraryElement library,
    List<LibraryElementImpl> visibleLibraries, {
    required String seedName,
  }) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final links = await _linksFor(visibleLibraries);
      if (links.isEmpty) return null;
      final seed = await builder().buildLinkedMirrorLibrary(
        resolver,
        inputId,
        outputId,
        library,
        visibleLibraries,
        links,
        seedName,
        true,
        const [],
      );
      if (seed.nothingLinked) return null;
      if (seed.stale.isEmpty) return seed.source;
      for (final entry in seed.stale.entries) {
        await _handleStale(entry.key, entry.value);
      }
    }
    throw StateError(
      'The reflection segments linked by $seedName are still stale after '
      'regenerating them.',
    );
  }

  /// The usable segments of the packages [visibleLibraries] belong to.
  Future<List<SegmentLink>> _linksFor(
    List<LibraryElementImpl> visibleLibraries,
  ) async {
    final packages = <String>{
      for (final library in visibleLibraries)
        if (library.uri.scheme == 'package' &&
            library.uri.pathSegments.isNotEmpty)
          library.uri.pathSegments.first,
    }.toList()..sort();
    final links = <SegmentLink>[];
    for (final package in packages) {
      if (!_links.containsKey(package)) {
        _links[package] = await _readAndCheck(package);
      }
      final link = _links[package];
      if (link != null) links.add(link);
    }
    return links;
  }

  /// Reads [package]'s manifest and checks the parts of its fingerprint that
  /// need no analysis: the format, the generator version, the package's
  /// sources and (for a path package) the runtime it resolves. A stale path
  /// segment is regenerated (or, in check mode, reported); a stale hosted one
  /// is left out.
  Future<SegmentLink?> _readAndCheck(String package) async {
    final root = _rootOf(package);
    if (root == null) return null;
    final manifestFile = File(segmentManifestPath(root, package));
    if (!manifestFile.existsSync()) return null;
    final hosted = _isHosted(package);
    final manifestYaml = manifestFile.readAsStringSync();
    var reason = _staleReason(root, package, manifestYaml);
    // Fingerprint current, another generator version: the segment is current
    // when this generator emits the same code for it (compared in memory);
    // forced, a path segment is regenerated and stamped with this version
    // (a check judges the code, whatever `force` says).
    final other = reason == null ? _otherGeneratorVersion(manifestYaml) : null;
    if (other != null) {
      final versions =
          'generated by $other, this is ${ReflectionGenVersionInfo.version}';
      if (options.force && !hosted && !options.checkOnly) {
        reason = versions;
      } else if (!await _sameCode(root, package, manifestYaml)) {
        reason = '$versions, and its code differs';
      } else if (options.verbose) {
        print('  The reflection segment of $package: $versions, same code.');
      }
    }
    if (reason == null) return _read(package, root, hosted);
    if (hosted) {
      stderr.writeln(
        '  WARNING: the reflection segment of $package (from the pub cache) '
        'is stale ($reason); its classes are generated into the seed.',
      );
      return null;
    }
    if (options.checkOnly) {
      _reportStale(root, package, reason);
      return _read(package, root, hosted)..acceptedStale = true;
    }
    await _regenerate(root, package, reason);
    return _read(package, root, hosted);
  }

  /// Handles a link the generator found stale against the program.
  Future<void> _handleStale(SegmentLink link, String reason) async {
    final package = link.packageName;
    if (link.hosted) {
      stderr.writeln(
        '  WARNING: the reflection segment of $package (from the pub cache) '
        'is stale ($reason); its classes are generated into the seed.',
      );
      _links[package] = null;
    } else if (options.checkOnly) {
      _reportStale(link.packageRoot, package, reason);
      link.acceptedStale = true;
    } else {
      await _regenerate(link.packageRoot, package, reason);
      _links[package] = _read(package, link.packageRoot, false);
    }
  }

  SegmentLink _read(String package, String root, bool hosted) =>
      SegmentLink.fromManifest(
        File(segmentManifestPath(root, package)).readAsStringSync(),
        packageName: package,
        packageRoot: root,
        hosted: hosted,
      );

  void _reportStale(String root, String package, String reason) {
    stderr.writeln('  STALE segment of $package: $reason');
    staleSegmentFiles
      ..add(segmentLibraryPath(root, package))
      ..add(segmentManifestPath(root, package));
  }

  /// Why the segment of [package] does not match its sources, or null.
  String? _staleReason(String root, String package, String manifestYaml) {
    final YamlMap manifest;
    try {
      manifest = loadYaml(manifestYaml) as YamlMap;
    } on Object catch (e) {
      return 'its manifest cannot be read ($e)';
    }
    if (manifest['formatVersion'] != segmentManifestFormatVersion) {
      return 'manifest format ${manifest['formatVersion']}, '
          'this generator writes $segmentManifestFormatVersion';
    }
    if (!File(segmentLibraryPath(root, package)).existsSync()) {
      return 'the segment library is missing';
    }
    if (manifest['sourcesHash'] !=
        segmentSourcesHash(root, segmentSourceFiles(root))) {
      return 'its sources changed';
    }
    if (!_isHosted(package)) {
      final runtime = _lockedVersion(root, options.packageName) ?? 'unknown';
      if (manifest['runtimeVersion'] != runtime) {
        return 'written for ${options.packageName} '
            '${manifest['runtimeVersion']}, the package resolves $runtime';
      }
    }
    return null;
  }

  /// The generator version the manifest names when it is not this one.
  String? _otherGeneratorVersion(String manifestYaml) {
    final Object? manifest;
    try {
      manifest = loadYaml(manifestYaml);
    } on Object {
      return null;
    }
    if (manifest is! YamlMap) return null;
    final version = '${manifest['generatorVersion']}';
    return version == ReflectionGenVersionInfo.version ? null : version;
  }

  /// Whether this generator emits, for the segment of [package] at [root],
  /// the library there and a manifest that differs at most in its
  /// `generatorVersion`: regenerated in memory (nothing is written), once per
  /// segment content and generator version on this machine (recorded in
  /// [_verificationsFile]). A segment that cannot be regenerated here (a
  /// package of the pub cache this machine cannot resolve) is not the same.
  Future<bool> _sameCode(
    String root,
    String package,
    String manifestYaml,
  ) async {
    final libraryFile = File(segmentLibraryPath(root, package));
    if (!libraryFile.existsSync()) return false;
    final key = sha256
        .convert(
          utf8.encode(
            '${ReflectionGenVersionInfo.version}\u0000$manifestYaml\u0000'
            '${libraryFile.readAsStringSync()}',
          ),
        )
        .toString();
    final verified = _readVerifications();
    if (verified.contains(key)) return true;
    final ReflectionSegmentOutcome outcome;
    try {
      outcome = await _withResolver(
        root,
        (resolver) => processReflectionSegment(
          root,
          resolver,
          verbose: options.verbose,
          reflectionPackageName: options.packageName,
          checkOnly: true,
          // Deciding whether to regenerate: the answer is no verdict.
          quiet: true,
        ),
      );
    } on Object catch (e) {
      if (options.verbose) {
        stderr.writeln('  The segment of $package cannot be compared: $e');
      }
      return false;
    }
    if (outcome.outcome != ReflectionFileOutcome.upToDate) return false;
    _writeVerifications({...verified, key});
    return true;
  }

  /// Where the segments found the same for this generator are recorded: the
  /// project's `.dart_tool/` (machine-local, never committed).
  String get _verificationsFile => p.join(
    projectRoot,
    '.dart_tool',
    'tom_reflection_generator',
    'segment_verifications.json',
  );

  Set<String> _readVerifications() {
    final file = File(_verificationsFile);
    if (!file.existsSync()) return <String>{};
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is List ? {for (final e in decoded) '$e'} : <String>{};
    } on Object {
      return <String>{};
    }
  }

  void _writeVerifications(Set<String> keys) {
    try {
      File(_verificationsFile)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(keys.toList()..sort()));
    } on FileSystemException {
      // A record that cannot be written only costs the next run a comparison.
    }
  }

  /// Runs [body] with a resolver for the package at [root].
  Future<T> _withResolver<T>(
    String root,
    Future<T> Function(LibraryResolver resolver) body,
  ) async {
    List<String>? summaryPaths;
    String? sdkSummaryPath;
    if (!options.noCache) {
      final cache = await runSummaryCacheStage(
        root,
        log: (_) {},
        cachePathDependencies: true,
      );
      summaryPaths = cache?.summaryPaths;
      sdkSummaryPath = cache?.sdkSummaryPath;
    }
    final resolver = await StandaloneLibraryResolver.create(
      root,
      librarySummaryPaths: summaryPaths,
      sdkSummaryPath: sdkSummaryPath,
      targetFiles: segmentSourceFiles(root),
    );
    try {
      return await body(resolver);
    } finally {
      resolver.dispose();
    }
  }

  /// Regenerates the segment of the path package at [root] in place.
  Future<void> _regenerate(String root, String package, String reason) async {
    print('  Regenerating the reflection segment of $package ($reason)...');
    final outcome = await _withResolver(
      root,
      (resolver) => processReflectionSegment(
        root,
        resolver,
        verbose: options.verbose,
        reflectionPackageName: options.packageName,
        force: options.force,
      ),
    );
    if (outcome.outcome == ReflectionFileOutcome.failed) {
      throw StateError('the reflection segment of $package failed');
    }
    if (outcome.outcome == ReflectionFileOutcome.generated) {
      regeneratedSegments.add(package);
    }
  }

  String? _rootOf(String package) {
    if (_packageRoots == null) _readPackageConfig();
    return _packageRoots![package];
  }

  bool _isHosted(String package) {
    if (options.hostedPackagesForTesting.contains(package)) return true;
    if (_packageSources == null) _readLock();
    return _packageSources![package] == 'hosted';
  }

  void _readPackageConfig() {
    _packageRoots = {};
    final config = File(
      p.join(projectRoot, '.dart_tool', 'package_config.json'),
    );
    if (!config.existsSync()) return;
    final json = jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
    final base = Uri.file(p.normalize(p.absolute(config.path)));
    for (final entry in (json['packages'] as List?) ?? const []) {
      if (entry is! Map) continue;
      final name = entry['name'];
      final rootUri = entry['rootUri'];
      if (name is! String || rootUri is! String) continue;
      final rootDir = base.resolve(rootUri);
      if (rootDir.scheme != 'file') continue;
      _packageRoots![name] = p.normalize(rootDir.toFilePath());
    }
  }

  void _readLock() {
    _packageSources = {};
    final lock = File(p.join(projectRoot, 'pubspec.lock'));
    if (!lock.existsSync()) return;
    final yaml = loadYaml(lock.readAsStringSync());
    final packages = yaml is YamlMap ? yaml['packages'] : null;
    if (packages is! YamlMap) return;
    for (final entry in packages.entries) {
      final value = entry.value;
      if (value is YamlMap) {
        _packageSources![entry.key as String] = '${value['source']}';
      }
    }
  }
}

/// The result of [processReflectionSegment].
class ReflectionSegmentOutcome {
  /// The outcome of the segment and its manifest together: stale when either
  /// is, written when either was.
  final ReflectionFileOutcome outcome;

  /// The files that are stale (check mode) or would be written (dry run).
  final List<String> paths;

  /// The packages the segment imports that its package does not declare
  /// under `dependencies:`, each with the libraries imported from it
  /// ([undeclaredSegmentImports]).
  final Map<String, List<String>> undeclaredImports;

  const ReflectionSegmentOutcome(
    this.outcome, [
    this.paths = const [],
    this.undeclaredImports = const {},
  ]);
}

/// The packages [segmentLibrary] imports that the package at [projectRoot]
/// does not declare under `dependencies:` in its pubspec, each with the
/// libraries imported from it, sorted.
///
/// A segment lives in `lib/`: an import of an undeclared package there is
/// refused by `dart pub publish` and reported by `dart analyze`
/// (`depend_on_referenced_packages`). The segment imports every library its
/// mirrors name, so an annotation a dependency only re-exports (`meta`
/// through Flutter) brings in a package the package never named.
/// `dev_dependencies` do not count; the package itself and `dart:` libraries
/// need no declaration.
Map<String, List<String>> undeclaredSegmentImports(
  String projectRoot,
  String segmentLibrary,
) {
  final pubspec = File(p.join(projectRoot, 'pubspec.yaml'));
  final yaml = pubspec.existsSync()
      ? loadYaml(pubspec.readAsStringSync())
      : null;
  final declared = <String>{
    if (yaml is Map && yaml['name'] is String) yaml['name'] as String,
    if (yaml is Map && yaml['dependencies'] is Map)
      for (final name in (yaml['dependencies'] as Map).keys) '$name',
  };
  final undeclared = <String, Set<String>>{};
  for (final match in _packageImport.allMatches(segmentLibrary)) {
    final package = match.group(2)!;
    if (declared.contains(package)) continue;
    (undeclared[package] ??= <String>{}).add(match.group(1)!);
  }
  return {
    for (final package in undeclared.keys.toList()..sort())
      package: undeclared[package]!.toList()..sort(),
  };
}

final _packageImport = RegExp(
  r"^import '(package:([A-Za-z0-9_]+)/[^']*)'",
  multiLine: true,
);

/// Where a package's reflection segment is written: `lib/src/` (shipped with
/// the package, not its public API).
String segmentLibraryPath(String projectRoot, String packageName) =>
    p.join(projectRoot, 'lib', 'src', '$packageName.reflection_segment.dart');

/// Where the segment's manifest is written, beside the segment.
String segmentManifestPath(String projectRoot, String packageName) => p.join(
  projectRoot,
  'lib',
  'src',
  '$packageName.reflection_segment.manifest.yaml',
);

/// The sources a package's segment is generated from: every `.dart` file
/// under its `lib/`, except generated reflection files, sorted.
List<String> segmentSourceFiles(String projectRoot) {
  final lib = Directory(p.join(projectRoot, 'lib'));
  if (!lib.existsSync()) return const [];
  return [
    for (final entity in lib.listSync(recursive: true))
      if (entity is File &&
          entity.path.endsWith('.dart') &&
          !entity.path.endsWith('.reflection.dart') &&
          !entity.path.endsWith('.reflection_segment.dart'))
        p.normalize(entity.absolute.path),
  ]..sort();
}

/// The SHA-256 of a package's segment sources ([segmentSourceFiles]): each
/// file's path relative to the project (with `/`) and its bytes, in sorted
/// path order.
String segmentSourcesHash(String projectRoot, List<String> files) {
  final relativeFiles = {
    for (final file in files) _projectRelative(file, projectRoot): file,
  };
  final bytes = <int>[];
  for (final relative in relativeFiles.keys.toList()..sort()) {
    final content = File(relativeFiles[relative]!).readAsBytesSync();
    bytes
      ..addAll(utf8.encode('$relative\u0000${content.length}\u0000'))
      ..addAll(content);
  }
  final Digest digest = sha256.convert(bytes);
  return digest.toString();
}

/// Generates (or checks) the reflection segment of the package at
/// [projectRoot] and its manifest: the reflection data of the classes
/// declared in the package, for every reflector that covers them and can
/// have a segment, with classes of other packages referred to by `Type`.
/// Both files go through [applyGeneratedOutput], so `--check` reports a
/// stale or missing segment as it reports a stale seed; [quiet] compares
/// without reporting (see [applyGeneratedOutput]).
Future<ReflectionSegmentOutcome> processReflectionSegment(
  String projectRoot,
  LibraryResolver resolver, {
  bool verbose = false,
  String reflectionPackageName = 'tom_reflection',
  bool checkOnly = false,
  bool dryRun = false,
  bool force = false,
  bool quiet = false,
}) async {
  final packageName = _getPackageName(projectRoot);
  try {
    final sources = segmentSourceFiles(projectRoot);
    final libraries = <LibraryElement>[];
    final visible = <LibraryElement>[];
    final seen = <String>{};
    for (final source in sources) {
      final library = await timedPhase(
        TimingPhase.entryPointResolution,
        () => resolver.resolveFile(source),
      );
      if (library == null) continue; // A part file.
      libraries.add(library);
      for (final reached in await _getTransitiveLibraries(library)) {
        if (seen.add(reached.identifier)) visible.add(reached);
      }
    }
    final generated =
        await GeneratorImplementation(
          reflectionPackageName: reflectionPackageName,
        ).buildSegmentLibrary(
          resolver,
          packageName,
          FileId(packageName, 'lib/src/$packageName.reflection_segment.dart'),
          libraries,
          visible.cast<LibraryElementImpl>(),
          SegmentFingerprintInputs(
            sourcesHash: segmentSourcesHash(projectRoot, sources),
            runtimeVersion:
                _lockedVersion(projectRoot, reflectionPackageName) ?? 'unknown',
            generatorVersion: ReflectionGenVersionInfo.version,
          ),
          true,
          const [],
        );
    generated.excludedReflectors.forEach((reflector, reason) {
      print('  No segment for $reflector: $reason.');
    });
    if (generated.library.isEmpty) {
      if (verbose) print('  Skipped segment: no reflection in $packageName');
      return const ReflectionSegmentOutcome(ReflectionFileOutcome.skipped);
    }
    final undeclared = quiet
        ? const <String, List<String>>{}
        : undeclaredSegmentImports(projectRoot, generated.library);
    undeclared.forEach((package, libraries) {
      stderr.writeln(
        '  WARNING: the reflection segment of $packageName imports '
        '${libraries.join(', ')}, but $package is not among the dependencies '
        'of $packageName: add $package to its pubspec\'s dependencies '
        '(dart pub publish refuses an undeclared import under lib/).',
      );
    });
    final libraryPath = segmentLibraryPath(projectRoot, packageName);
    final manifestPath = segmentManifestPath(projectRoot, packageName);
    // The same code from another generator version: the library is byte for
    // byte what this generator emits and the manifest differs at most in
    // `generatorVersion`. Both files stay as they are, the old version
    // included (it names the generator that last changed the code). A check
    // judges the code, so `force` (buildkit forwards it to run the step
    // anyway) does not turn the version stamp into a difference.
    if ((!force || checkOnly) &&
        _sameFile(libraryPath, generated.library) &&
        _sameManifest(manifestPath, generated.manifest)) {
      return ReflectionSegmentOutcome(
        ReflectionFileOutcome.upToDate,
        const [],
        undeclared,
      );
    }
    final outputs = {
      libraryPath: generated.library,
      manifestPath: generated.manifest,
    };
    if (!checkOnly && !dryRun) {
      Directory(p.join(projectRoot, 'lib', 'src')).createSync(recursive: true);
    }
    final outcomes = <String, ReflectionFileOutcome>{
      for (final entry in outputs.entries)
        entry.key: applyGeneratedOutput(
          outputPath: entry.key,
          generatedSource: entry.value,
          checkOnly: checkOnly,
          dryRun: dryRun,
          force: force,
          quiet: quiet,
        ),
    };
    List<String> pathsWith(ReflectionFileOutcome outcome) => [
      for (final entry in outcomes.entries)
        if (entry.value == outcome) entry.key,
    ];
    final stale = pathsWith(ReflectionFileOutcome.stale);
    if (stale.isNotEmpty) {
      return ReflectionSegmentOutcome(
        ReflectionFileOutcome.stale,
        stale,
        undeclared,
      );
    }
    final wouldWrite = pathsWith(ReflectionFileOutcome.wouldWrite);
    if (wouldWrite.isNotEmpty) {
      return ReflectionSegmentOutcome(
        ReflectionFileOutcome.wouldWrite,
        wouldWrite,
        undeclared,
      );
    }
    if (outcomes.values.contains(ReflectionFileOutcome.generated)) {
      return ReflectionSegmentOutcome(
        ReflectionFileOutcome.generated,
        const [],
        undeclared,
      );
    }
    return ReflectionSegmentOutcome(
      ReflectionFileOutcome.upToDate,
      const [],
      undeclared,
    );
  } catch (e, stack) {
    stderr.writeln('  FAILED: the reflection segment of $packageName: $e');
    if (verbose) stderr.writeln(stack);
    return const ReflectionSegmentOutcome(ReflectionFileOutcome.failed);
  }
}

/// Whether the file at [path] holds exactly [content].
bool _sameFile(String path, String content) {
  final file = File(path);
  return file.existsSync() && file.readAsStringSync() == content;
}

/// Whether the manifest at [path] says what [content] says but for the
/// `generatorVersion` line ([withoutGeneratorVersion]).
bool _sameManifest(String path, String content) {
  final file = File(path);
  return file.existsSync() &&
      withoutGeneratorVersion(file.readAsStringSync()) ==
          withoutGeneratorVersion(content);
}

final RegExp _generatorVersionLine = RegExp(
  r'^generatorVersion:.*$\n?',
  multiLine: true,
);

/// A segment manifest without its `generatorVersion` line: what two
/// generator versions that emit the same code agree on.
String withoutGeneratorVersion(String manifest) =>
    manifest.replaceAll(_generatorVersionLine, '');

/// The version of [package] the lock at [projectRoot] resolves, or null.
String? _lockedVersion(String projectRoot, String package) {
  final lock = File(p.join(projectRoot, 'pubspec.lock'));
  if (!lock.existsSync()) return null;
  final yaml = loadYaml(lock.readAsStringSync());
  if (yaml is! YamlMap) return null;
  final entry = (yaml['packages'] as YamlMap?)?[package];
  return entry is YamlMap ? '${entry['version']}' : null;
}

/// Reads the package name from the `pubspec.yaml` at [projectRoot].
String _getPackageName(String projectRoot) {
  final pubspecFile = File(p.join(projectRoot, 'pubspec.yaml'));
  if (pubspecFile.existsSync()) {
    final content = pubspecFile.readAsStringSync();
    final match = RegExp(
      r'^name:\s*(\S+)',
      multiLine: true,
    ).firstMatch(content);
    if (match != null) {
      return match.group(1)!;
    }
  }
  return p.basename(projectRoot);
}

/// Heuristic check that [library] (or its visible libraries) references the
/// reflection [packageName].
Future<bool> _usesReflection(
  LibraryElement library,
  LibraryResolver resolver,
  String packageName,
) async {
  final identifier = library.identifier;

  try {
    final libs = await resolver.libraries;
    for (final lib in libs) {
      if (lib.identifier.contains(packageName)) {
        return true;
      }
    }
  } catch (_) {
    // Fall back to simple identifier check.
  }

  return identifier.contains(packageName);
}

/// Collects all libraries transitively imported or exported by [entryPoint].
///
/// Mirrors build_runner's behaviour of only seeing libraries reachable from the
/// entry point, excluding test files that aren't imported.
Future<List<LibraryElement>> _getTransitiveLibraries(
  LibraryElement entryPoint,
) async {
  final libs = <LibraryElement>[entryPoint];
  final seen = <String>{entryPoint.identifier};
  final toProcess = [entryPoint];

  while (toProcess.isNotEmpty) {
    final lib = toProcess.removeLast();

    for (final importedLib in lib.firstFragment.importedLibraries) {
      final id = importedLib.identifier;
      if (seen.contains(id)) continue;
      seen.add(id);

      libs.add(importedLib);
      toProcess.add(importedLib);
    }

    for (final exportedLib in lib.exportedLibraries) {
      final id = exportedLib.identifier;
      if (seen.contains(id)) continue;
      seen.add(id);

      libs.add(exportedLib);
      toProcess.add(exportedLib);
    }
  }

  return libs;
}

/// [path] relative to [root], with `/` as separator on every platform: the
/// form reports and the generated files name a project file in, the same on
/// every host.
String _projectRelative(String path, String root) =>
    p.posix.joinAll(p.split(p.relative(path, from: root)));

/// The output written for the input [inputPath]: its `.dart` extension
/// replaced by the output extension (only the extension: a `.dart` elsewhere
/// in the path, `my.dart_tool/...`, stays).
String _outputPathOf(String inputPath, ReflectionGenerationOptions options) =>
    '${p.withoutExtension(inputPath)}${options.outputExtension}';
