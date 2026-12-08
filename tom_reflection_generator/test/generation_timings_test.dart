/// The `--timings` breakdown: it measures, and changes nothing it measures.
///
/// Two halves. The unit tests hold the accounting — self time against
/// inclusive time, re-entered phases, the phase recorded from a callback, the
/// classification of a library URI by its origin — without the analyzer. The
/// end-to-end test runs the real generator over a fixture twice, without and
/// with timings, and requires byte-identical output and a report that names
/// the phases a generation passes through.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/src/timing/generation_timings.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

void main() {
  group('GenerationTimings accounting', () {
    test('hooks run their body and record nothing when timings are off', () {
      expect(GenerationTimings.current, isNull);
      expect(timedPhaseSync('a', () => 42), 42);
      countLookup(TimingLookup.resolvedLibrary, 'x');
      expect(GenerationTimings.current, isNull);
    });

    test('self times exclude nested phases and add up', () async {
      final timings = _timings();
      await timings.run(() async {
        await timedPhase('outer', () async {
          _spin(20);
          await timedPhase('inner', () async => _spin(30));
          _spin(20);
        });
      });

      final outer = timings.phases['outer']!;
      final inner = timings.phases['inner']!;
      expect(outer.calls, 1);
      expect(inner.calls, 1);
      expect(inner.selfMicros, inner.inclusiveMicros);
      expect(
        outer.inclusiveMicros,
        greaterThanOrEqualTo(outer.selfMicros + inner.inclusiveMicros),
      );
      expect(outer.selfMicros, greaterThanOrEqualTo(40000));
      expect(outer.selfMicros, lessThan(outer.inclusiveMicros));
      expect(
        outer.selfMicros + inner.selfMicros,
        lessThanOrEqualTo(timings.totalMicros),
      );
    });

    test('a re-entered phase counts its inclusive time once', () async {
      final timings = _timings();
      await timings.run(() async {
        await timedPhase('rec', () async {
          _spin(10);
          await timedPhase('rec', () async => _spin(10));
        });
      });

      final rec = timings.phases['rec']!;
      expect(rec.calls, 2);
      // Self time covers both levels; inclusive only the outer one.
      expect(rec.selfMicros, greaterThanOrEqualTo(20000));
      expect(rec.inclusiveMicros, lessThanOrEqualTo(rec.selfMicros + 2000));
    });

    test('interleaved futures keep their own parent phase', () async {
      final timings = _timings();
      await timings.run(() async {
        final gate = Completer<void>();
        final a = timedPhase('a', () async {
          await gate.future;
          await timedPhase('a.child', () async => _spin(5));
        });
        final b = timedPhase('b', () async {
          gate.complete();
          await timedPhase('b.child', () async => _spin(5));
        });
        await Future.wait([a, b]);
      });

      // Each child's time came off its own parent's self time.
      for (final name in ['a', 'b']) {
        final parent = timings.phases[name]!;
        final child = timings.phases['$name.child']!;
        expect(
          parent.selfMicros,
          lessThanOrEqualTo(parent.inclusiveMicros - child.inclusiveMicros),
          reason: '$name lost its child to the other phase',
        );
      }
    });

    test('a phase recorded from a callback nests in the current one', () async {
      final timings = _timings();
      await timings.run(() async {
        await timedPhase('stage', () async {
          _spin(10);
          GenerationTimings.current!.recordNestedPhase('part', 5000);
        });
      });

      final stage = timings.phases['stage']!;
      expect(timings.phases['part']!.selfMicros, 5000);
      expect(stage.selfMicros, stage.inclusiveMicros - 5000);
    });

    test('elements count every mirror, time only the outermost', () async {
      final timings = _timings();
      final uri = Uri.parse('package:own/a.dart');
      await timings.run(() async {
        await timedElement(uri, MirrorKind.classMirror, () async {
          _spin(10);
          await timedElement(
            uri,
            MirrorKind.parameterMirror,
            () async => _spin(10),
          );
        });
      });

      final own = timings.origins[ElementOrigin.ownPackage]!;
      expect(own.counts[MirrorKind.classMirror], 1);
      expect(own.counts[MirrorKind.parameterMirror], 1);
      expect(own.micros, greaterThanOrEqualTo(20000));
      expect(own.micros, lessThan(timings.totalMicros + 1));
    });

    test('lookups count calls and distinct libraries', () async {
      final timings = _timings();
      await timings.run(() async {
        countLookup(TimingLookup.resolvedLibrary, 'lib/a.dart');
        countLookup(TimingLookup.resolvedLibrary, 'lib/a.dart');
        countLookup(TimingLookup.resolvedLibrary, 'lib/b.dart');
      });

      final lookup = timings.lookups[TimingLookup.resolvedLibrary]!;
      expect(lookup.calls, 3);
      expect(lookup.libraries, {'lib/a.dart', 'lib/b.dart'});
    });
  });

  group('GenerationTimings.originOf', () {
    final timings = GenerationTimings(
      ownPackageName: 'own',
      packageSources: {
        'own': 'path',
        'sibling': 'path',
        'timezone': 'hosted',
        'forked': 'git',
        'flutter': 'sdk',
      },
    );

    test('classifies by scheme and lock source', () {
      expect(
        timings.originOf(Uri.parse('dart:core')),
        ElementOrigin.sdk,
      );
      expect(
        timings.originOf(Uri.parse('package:flutter/widgets.dart')),
        ElementOrigin.sdk,
      );
      expect(
        timings.originOf(Uri.parse('package:own/a.dart')),
        ElementOrigin.ownPackage,
      );
      expect(
        timings.originOf(Uri.parse('file:///x/bin/main.dart')),
        ElementOrigin.ownPackage,
      );
      expect(
        timings.originOf(Uri.parse('package:sibling/b.dart')),
        ElementOrigin.pathPackage,
      );
      expect(
        timings.originOf(Uri.parse('package:timezone/timezone.dart')),
        ElementOrigin.hostedPackage,
      );
      expect(
        timings.originOf(Uri.parse('package:forked/f.dart')),
        ElementOrigin.gitPackage,
      );
      expect(
        timings.originOf(Uri.parse('package:missing/m.dart')),
        ElementOrigin.unknown,
      );
      expect(timings.originOf(null), ElementOrigin.unknown);
    });

    test('forProject reads the package name and the lock', () {
      final root = Directory.current.path;
      final own = GenerationTimings.forProject(root);
      expect(own.ownPackageName, 'tom_reflection_generator');
      expect(
        own.originOf(Uri.parse('package:analyzer/x.dart')),
        ElementOrigin.hostedPackage,
      );
    });
  });

  group('--timings end to end', () {
    final packageRoot = Directory.current.path;
    final fixture = p.join(
      packageRoot,
      'test',
      'fixtures',
      'timings_fixture.dart',
    );
    final generated = p.join(
      packageRoot,
      'test',
      'fixtures',
      'timings_fixture.reflection.dart',
    );

    tearDownAll(() {
      final file = File(generated);
      if (file.existsSync()) file.deleteSync();
    });

    test(
      'output is byte-identical with timings, and the report names the phases',
      () async {
        final plain = await generateReflection(
          projectRoot: packageRoot,
          targets: [fixture],
        );
        expect(plain.failedCount, 0);
        expect(plain.processedCount, 1);
        final withoutTimings = File(generated).readAsStringSync();
        File(generated).deleteSync();

        final printed = StringBuffer();
        final timed = await runZoned(
          () => generateReflection(
            projectRoot: packageRoot,
            targets: [fixture],
            options: const ReflectionGenerationOptions(timings: true),
          ),
          zoneSpecification: ZoneSpecification(
            print: (self, parent, zone, line) => printed.writeln(line),
          ),
        );
        expect(timed.failedCount, 0);
        expect(timed.processedCount, 1);
        expect(File(generated).readAsStringSync(), withoutTimings);

        final report = printed.toString();
        for (final phase in [
          TimingPhase.pubCachePreflight,
          TimingPhase.dependencyResolution,
          TimingPhase.summaryCacheStage,
          TimingPhase.analysisContextCreation,
          TimingPhase.entryPointResolution,
          TimingPhase.worldComputation,
          TimingPhase.classSetClosure,
          TimingPhase.mirrorGeneration,
          TimingPhase.metadataExtraction,
          TimingPhase.constantExtraction,
          TimingPhase.typeCodes,
          TimingPhase.importCollection,
          TimingPhase.formatting,
          TimingPhase.outputWrite,
        ]) {
          expect(report, contains(phase), reason: 'phase "$phase" missing');
        }
        expect(report, contains(ElementOrigin.ownPackage.label));
        expect(report, contains(ElementOrigin.sdk.label));
        expect(report, contains(TimingLookup.resolvedLibrary));
        expect(report, contains(TimingLookup.declarationAst));
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );
  });
}

GenerationTimings _timings() =>
    GenerationTimings(ownPackageName: 'own', packageSources: const {});

/// Busy-waits [ms] milliseconds, so a phase has a measurable, known minimum.
void _spin(int ms) {
  final stopwatch = Stopwatch()..start();
  while (stopwatch.elapsedMilliseconds < ms) {}
}
