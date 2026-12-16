// Copyright (c) 2026. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// Opt-in timing breakdown of a reflection-generation run (`--timings`).
///
/// A run with timings measures where its wall time goes, per phase, and how
/// the mirror-generation time divides over the origin of the elements it
/// mirrors (own package, other path package, hosted package, SDK).
///
/// Off by default, and then free: every hook ([timedPhase], [timedPhaseSync],
/// [timedElement], [countLookup]) calls straight through outside
/// [GenerationTimings.run]. The generated output never depends on it.
///
/// The phase mechanics — phases nested through zone values with self and
/// inclusive time (a re-entered phase counted once), counted lookups, the
/// phase table — are tom_analyzer_shared's [PhaseTimings], shared with
/// tom_d4rt_generator's `--timings`. The phases, the element origins, the
/// mirror kinds and their tables are this generator's.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_analyzer_shared/phase_timings.dart';
import 'package:yaml/yaml.dart';

export 'package:tom_analyzer_shared/phase_timings.dart'
    show CountStats, PhaseStats, timedPhase, timedPhaseSync;

/// Where a mirrored element is declared, relative to the project generating.
enum ElementOrigin {
  /// The project's own package (its `lib/`, `bin/`, `test/`, ... files).
  ownPackage('own package'),

  /// Another package the project takes by `path`.
  pathPackage('path package'),

  /// A package from a package server (`hosted`, normally pub.dev).
  hostedPackage('hosted package'),

  /// A package from git.
  gitPackage('git package'),

  /// The Dart or Flutter SDK (`dart:*`, and packages of `source: sdk`, e.g.
  /// `package:flutter`).
  sdk('SDK (dart:*, flutter)'),

  /// Not classifiable (no library, or a package missing from the lock).
  unknown('unknown');

  const ElementOrigin(this.label);

  /// Label in the report.
  final String label;
}

/// What kind of mirror an element produced.
enum MirrorKind {
  /// A class mirror (`ClassMirrorImpl`).
  classMirror,

  /// A member mirror: method, getter, setter, constructor, field or
  /// top-level variable.
  memberMirror,

  /// A parameter mirror.
  parameterMirror,

  /// A type-variable mirror.
  typeVariableMirror,
}

/// The phase names, in the order the report lists them.
///
/// A phase that never ran is left out of the report; a phase name not in this
/// list is listed after these.
abstract final class TimingPhase {
  static const pubCachePreflight = 'pub-cache preflight';
  static const summaryCacheStage = 'summary cache stage';
  static const dependencyResolution = 'dependency resolution';
  static const targetCollection = 'target collection';
  static const analysisContextCreation = 'analysis context creation';
  static const entryPointResolution = 'entry-point resolution';
  static const reflectionUseCheck = 'reflection-use check';
  static const visibleLibraries = 'visible libraries';
  static const buildMirrorLibrary = 'mirror library (glue)';
  static const worldComputation = 'world computation';
  static const classSetClosure = 'class set closure (quantifiers)';
  static const mirrorGeneration = 'mirror generation (the rest)';
  static const metadataExtraction = 'metadata extraction';
  static const constantExtraction = 'constant / default-value extraction';
  static const typeCodes = 'type codes (type indices, reflected types)';
  static const resolvedLibraryLookup = 'resolved-library lookup';
  static const declarationAstLookup = 'declaration-AST lookup';
  static const importCollection = 'import collection';
  static const layout = 'layout (line breaks)';
  static const outputWrite = 'output write / compare';

  /// The report order.
  static const order = <String>[
    pubCachePreflight,
    targetCollection,
    dependencyResolution,
    summaryCacheStage,
    analysisContextCreation,
    entryPointResolution,
    reflectionUseCheck,
    visibleLibraries,
    buildMirrorLibrary,
    worldComputation,
    classSetClosure,
    mirrorGeneration,
    metadataExtraction,
    constantExtraction,
    typeCodes,
    resolvedLibraryLookup,
    declarationAstLookup,
    importCollection,
    layout,
    outputWrite,
  ];
}

/// The counted lookups: calls and the distinct libraries they hit.
abstract final class TimingLookup {
  static const resolvedLibrary = '_getResolvedLibrary';
  static const declarationAst = '_getDeclarationAst';
}

/// Accumulated mirror generation of one [ElementOrigin].
class OriginStats {
  /// Mirrors generated, per kind.
  final Map<MirrorKind, int> counts = {
    for (final kind in MirrorKind.values) kind: 0,
  };

  /// Microseconds spent generating these mirrors (inclusive of the metadata,
  /// constant and type work done for them).
  int micros = 0;
}

/// Zone key of the active [GenerationTimings].
final Object _timingsKey = Object();

/// Zone key marking that an element's time is being measured already, so a
/// nested element (a parameter inside a method) is not counted twice.
final Object _elementKey = Object();

/// The timing breakdown of one run. Created per run with [forProject] and
/// activated with [run].
class GenerationTimings {
  /// Creates a collector that classifies `package:` URIs with [packageSources]
  /// (package name to its `pubspec.lock` source: `hosted`, `path`, `sdk`,
  /// `git`) and treats [ownPackageName] as the project itself.
  GenerationTimings({
    required this.ownPackageName,
    required Map<String, String> packageSources,
  }) : _packageSources = packageSources;

  /// A collector for the project at [projectRoot], reading its package name
  /// from `pubspec.yaml` and the package sources from `pubspec.lock`.
  factory GenerationTimings.forProject(String projectRoot) {
    var ownName = p.basename(projectRoot);
    final pubspec = File(p.join(projectRoot, 'pubspec.yaml'));
    if (pubspec.existsSync()) {
      final yaml = loadYaml(pubspec.readAsStringSync());
      if (yaml is YamlMap && yaml['name'] is String) {
        ownName = yaml['name'] as String;
      }
    }
    final sources = <String, String>{};
    final lock = File(p.join(projectRoot, 'pubspec.lock'));
    if (lock.existsSync()) {
      final yaml = loadYaml(lock.readAsStringSync());
      final packages = yaml is YamlMap ? yaml['packages'] : null;
      if (packages is YamlMap) {
        for (final entry in packages.entries) {
          final value = entry.value;
          if (value is YamlMap && value['source'] is String) {
            sources[entry.key as String] = value['source'] as String;
          }
        }
      }
    }
    return GenerationTimings(ownPackageName: ownName, packageSources: sources);
  }

  /// The collector of the run in progress, null when timings are off.
  static GenerationTimings? get current =>
      Zone.current[_timingsKey] as GenerationTimings?;

  /// The project's own package name.
  final String ownPackageName;

  final Map<String, String> _packageSources;

  final PhaseTimings _timings = PhaseTimings();

  /// Phase statistics by phase name ([TimingPhase]).
  Map<String, PhaseStats> get phases => _timings.phases;

  /// Mirror-generation statistics by origin.
  final Map<ElementOrigin, OriginStats> origins = {};

  /// Lookup statistics by lookup name ([TimingLookup]): calls and the
  /// distinct libraries asked for ([CountStats.keys]).
  Map<String, CountStats> get lookups => _timings.counts;

  /// Microseconds from the start of [run] to its end (or to now, while it
  /// runs).
  int get totalMicros => _timings.totalMicros;

  /// Runs [body] with this collector active (see [current]).
  Future<T> run<T>(Future<T> Function() body) =>
      _timings.run(() => runZoned(body, zoneValues: {_timingsKey: this}));

  /// Measures [body] as phase [name].
  Future<T> phase<T>(String name, Future<T> Function() body) =>
      _timings.phase(name, body);

  /// Measures the synchronous [body] as phase [name].
  T phaseSync<T>(String name, T Function() body) =>
      _timings.phaseSync(name, body);

  /// Records a phase [name] of [micros] that already ended, nested in the
  /// phase entered now. Used where a phase boundary is only visible from a
  /// callback (dependency resolution inside the summary cache stage).
  void recordNestedPhase(String name, int micros) =>
      _timings.recordNestedPhase(name, micros);

  /// Measures [body], the generation of one mirror of [kind] for an element
  /// declared in the library [libraryUri], and adds it to that origin.
  ///
  /// An element measured while another is (a parameter generated from its
  /// method's code) counts its mirror but not its time, which the enclosing
  /// element already holds.
  Future<T> element<T>(
    Uri? libraryUri,
    MirrorKind kind,
    Future<T> Function() body,
  ) async {
    final stats = origins.putIfAbsent(originOf(libraryUri), OriginStats.new);
    stats.counts[kind] = stats.counts[kind]! + 1;
    if (Zone.current[_elementKey] == true) return body();
    final stopwatch = Stopwatch()..start();
    try {
      return await runZoned(body, zoneValues: {_elementKey: true});
    } finally {
      stats.micros += stopwatch.elapsedMicroseconds;
    }
  }

  /// Counts one call of [lookup] for the library [libraryId].
  void count(String lookup, String libraryId) =>
      _timings.count(lookup, libraryId);

  /// The origin of an element declared in the library at [uri].
  ElementOrigin originOf(Uri? uri) {
    if (uri == null) return ElementOrigin.unknown;
    switch (uri.scheme) {
      case 'dart':
        return ElementOrigin.sdk;
      case 'file':
        return ElementOrigin.ownPackage;
      case 'package':
        final name = uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;
        if (name == ownPackageName) return ElementOrigin.ownPackage;
        return switch (_packageSources[name]) {
          'path' => ElementOrigin.pathPackage,
          'hosted' => ElementOrigin.hostedPackage,
          'git' => ElementOrigin.gitPackage,
          'sdk' => ElementOrigin.sdk,
          _ => ElementOrigin.unknown,
        };
      default:
        return ElementOrigin.unknown;
    }
  }

  /// The breakdown as text: the phase table, the origin table and the lookup
  /// counts.
  String report() {
    final total = totalMicros;
    final out = StringBuffer(
      _timings.report(
        title: 'Reflection timings (--timings)',
        order: TimingPhase.order,
      ),
    );

    // Origins.
    if (origins.isNotEmpty) {
      final elementTotal = origins.values.fold(0, (sum, o) => sum + o.micros);
      final originRows = <List<String>>[];
      for (final origin in ElementOrigin.values) {
        final stats = origins[origin];
        if (stats == null) continue;
        originRows.add([
          origin.label,
          '${stats.counts[MirrorKind.classMirror]}',
          '${stats.counts[MirrorKind.memberMirror]}',
          '${stats.counts[MirrorKind.parameterMirror]}',
          '${stats.counts[MirrorKind.typeVariableMirror]}',
          PhaseTimings.formatSeconds(stats.micros),
          PhaseTimings.formatPercent(stats.micros, elementTotal),
          PhaseTimings.formatPercent(stats.micros, total),
        ]);
      }
      out
        ..writeln()
        ..writeln(
          'Mirror generation by origin of the element '
          '(${PhaseTimings.formatSeconds(elementTotal)} s in element mirrors)',
        )
        ..writeln()
        ..writeln(
          PhaseTimings.formatTable(
            [
              'Origin',
              'Classes',
              'Members',
              'Parameters',
              'Type vars',
              'Seconds',
              '% of elements',
              '% of total',
            ],
            originRows,
            rightAligned: {1, 2, 3, 4, 5, 6, 7},
          ),
        );
    }

    // Lookups.
    if (lookups.isNotEmpty) {
      out
        ..writeln()
        ..writeln('Lookups');
      for (final entry in lookups.entries) {
        out.writeln(
          '  ${entry.key}: ${entry.value.calls} call(s), '
          '${entry.value.keys.length} distinct librar'
          '${entry.value.keys.length == 1 ? 'y' : 'ies'}',
        );
      }
    }
    return out.toString();
  }
}

/// Measures [body] as one mirror of [kind] for an element of the library at
/// [libraryUri] when timings are on; otherwise just runs it.
Future<T> timedElement<T>(
  Uri? libraryUri,
  MirrorKind kind,
  Future<T> Function() body,
) {
  final timings = GenerationTimings.current;
  return timings == null ? body() : timings.element(libraryUri, kind, body);
}

/// Counts one call of [lookup] for [libraryId] when timings are on.
void countLookup(String lookup, String libraryId) =>
    timedCount(lookup, libraryId);
