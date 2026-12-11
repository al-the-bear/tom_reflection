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
/// [timedElement], [countLookup]) first asks [GenerationTimings.current], which
/// is null outside [GenerationTimings.run], and calls straight through. The
/// generated output never depends on it.
///
/// **Self time and inclusive time.** Phases nest (metadata extraction runs
/// inside mirror generation, a resolved-library lookup inside metadata
/// extraction). Each phase records its *self* time (elapsed minus the time of
/// the phases nested in it) and its *inclusive* time (elapsed, counted once
/// when a phase re-enters itself). Self times add up to the measured total,
/// which is what makes the table a breakdown. The nesting is carried in zone
/// values, not in a stack, so a phase started by a future that runs
/// interleaved with another (the generator has `unawaited` calls) still finds
/// its own parent.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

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
  static const formatting = 'formatting (DartFormatter)';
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
    formatting,
    outputWrite,
  ];
}

/// The counted lookups: calls and the distinct libraries they hit.
abstract final class TimingLookup {
  static const resolvedLibrary = '_getResolvedLibrary';
  static const declarationAst = '_getDeclarationAst';
}

/// Accumulated time of one phase.
class PhaseStats {
  /// Number of times the phase was entered.
  int calls = 0;

  /// Microseconds spent in the phase itself, nested phases excluded.
  int selfMicros = 0;

  /// Microseconds from entering the outermost instance to leaving it.
  int inclusiveMicros = 0;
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

/// Calls of one lookup and the libraries they asked for.
class LookupStats {
  /// Number of calls.
  int calls = 0;

  /// The distinct libraries asked for, by identifier.
  final Set<String> libraries = {};
}

/// One entered phase; the zone value that gives nested phases their parent.
class _Frame {
  _Frame(this.name, this.parent);

  final String name;
  final _Frame? parent;

  /// Microseconds of the phases nested directly in this one.
  int childMicros = 0;

  bool hasAncestorNamed(String phase) {
    for (var frame = parent; frame != null; frame = frame.parent) {
      if (frame.name == phase) return true;
    }
    return false;
  }
}

/// Zone key of the active [GenerationTimings].
final Object _timingsKey = Object();

/// Zone key of the innermost entered phase.
final Object _frameKey = Object();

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

  /// Phase statistics by phase name.
  final Map<String, PhaseStats> phases = {};

  /// Mirror-generation statistics by origin.
  final Map<ElementOrigin, OriginStats> origins = {};

  /// Lookup statistics by lookup name ([TimingLookup]).
  final Map<String, LookupStats> lookups = {};

  final Stopwatch _total = Stopwatch();

  /// Microseconds from the start of [run] to its end (or to now, while it
  /// runs).
  int get totalMicros => _total.elapsedMicroseconds;

  /// Runs [body] with this collector active (see [current]).
  Future<T> run<T>(Future<T> Function() body) async {
    _total.start();
    try {
      return await runZoned(body, zoneValues: {_timingsKey: this});
    } finally {
      _total.stop();
    }
  }

  /// Measures [body] as phase [name].
  Future<T> phase<T>(String name, Future<T> Function() body) async {
    final frame = _Frame(name, Zone.current[_frameKey] as _Frame?);
    final stopwatch = Stopwatch()..start();
    try {
      return await runZoned(body, zoneValues: {_frameKey: frame});
    } finally {
      _close(frame, stopwatch.elapsedMicroseconds);
    }
  }

  /// Measures the synchronous [body] as phase [name].
  T phaseSync<T>(String name, T Function() body) {
    final frame = _Frame(name, Zone.current[_frameKey] as _Frame?);
    final stopwatch = Stopwatch()..start();
    try {
      return runZoned(body, zoneValues: {_frameKey: frame});
    } finally {
      _close(frame, stopwatch.elapsedMicroseconds);
    }
  }

  /// Records a phase [name] of [micros] that already ended, nested in the
  /// phase entered now. Used where a phase boundary is only visible from a
  /// callback (dependency resolution inside the summary cache stage).
  void recordNestedPhase(String name, int micros) {
    final parent = Zone.current[_frameKey] as _Frame?;
    _close(_Frame(name, parent), micros);
  }

  void _close(_Frame frame, int elapsed) {
    final stats = phases.putIfAbsent(frame.name, PhaseStats.new);
    stats.calls++;
    stats.selfMicros += elapsed - frame.childMicros;
    if (!frame.hasAncestorNamed(frame.name)) stats.inclusiveMicros += elapsed;
    frame.parent?.childMicros += elapsed;
  }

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
  void count(String lookup, String libraryId) {
    final stats = lookups.putIfAbsent(lookup, LookupStats.new);
    stats.calls++;
    stats.libraries.add(libraryId);
  }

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
    final out = StringBuffer()
      ..writeln()
      ..writeln('Reflection timings (--timings), total ${_s(total)} s')
      ..writeln();

    // Phases.
    final names = [
      ...TimingPhase.order.where(phases.containsKey),
      ...phases.keys.where((name) => !TimingPhase.order.contains(name)),
    ];
    var selfSum = 0;
    final phaseRows = <List<String>>[];
    for (final name in names) {
      final stats = phases[name]!;
      selfSum += stats.selfMicros;
      phaseRows.add([
        name,
        '${stats.calls}',
        _s(stats.selfMicros),
        _pct(stats.selfMicros, total),
        _s(stats.inclusiveMicros),
      ]);
    }
    phaseRows.add([
      'unattributed',
      '',
      _s(total - selfSum),
      _pct(total - selfSum, total),
      '',
    ]);
    out.writeln(
      _table(
        ['Phase', 'Calls', 'Self s', 'Self %', 'Inclusive s'],
        phaseRows,
        rightAligned: {1, 2, 3, 4},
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
          _s(stats.micros),
          _pct(stats.micros, elementTotal),
          _pct(stats.micros, total),
        ]);
      }
      out
        ..writeln()
        ..writeln(
          'Mirror generation by origin of the element '
          '(${_s(elementTotal)} s in element mirrors)',
        )
        ..writeln()
        ..writeln(
          _table(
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
          '${entry.value.libraries.length} distinct librar'
          '${entry.value.libraries.length == 1 ? 'y' : 'ies'}',
        );
      }
    }
    return out.toString();
  }

  static String _s(int micros) => (micros / 1e6).toStringAsFixed(2);

  static String _pct(int part, int whole) =>
      whole == 0 ? '' : '${(100 * part / whole).toStringAsFixed(1)} %';

  static String _table(
    List<String> header,
    List<List<String>> rows, {
    Set<int> rightAligned = const {},
  }) {
    final widths = [
      for (var i = 0; i < header.length; i++)
        [header[i], ...rows.map((r) => r[i])]
            .map((cell) => cell.length)
            .reduce((a, b) => a > b ? a : b),
    ];
    String line(List<String> cells) => [
      for (var i = 0; i < cells.length; i++)
        rightAligned.contains(i)
            ? cells[i].padLeft(widths[i])
            : cells[i].padRight(widths[i]),
    ].join('  ').trimRight();
    return [
      line(header),
      line([for (final w in widths) '-' * w]),
      ...rows.map(line),
    ].join('\n');
  }
}

/// Measures [body] as phase [name] when timings are on; otherwise just runs it.
Future<T> timedPhase<T>(String name, Future<T> Function() body) {
  final timings = GenerationTimings.current;
  return timings == null ? body() : timings.phase(name, body);
}

/// Synchronous [timedPhase].
T timedPhaseSync<T>(String name, T Function() body) {
  final timings = GenerationTimings.current;
  return timings == null ? body() : timings.phaseSync(name, body);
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
void countLookup(String lookup, String libraryId) {
  GenerationTimings.current?.count(lookup, libraryId);
}
