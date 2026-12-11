/// A run that has nothing to change writes nothing (build_tom reflbin1,
/// decision (a)): an output whose bytes are the same is left alone, and a
/// reflection segment made by another generator version whose code the
/// current one would emit the same is kept as it is, its old
/// `generatorVersion` included. `--force` rewrites every output.
///
/// A generator release is simulated by writing an old `generatorVersion`
/// into a segment's manifest.
///
/// Test IDs: RGKEEP-1..8.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

import 'support/link_packages.dart';

const oldVersion = '0.0.1';
final _version = RegExp(r"^generatorVersion: '([^']*)'$", multiLine: true);

/// Writes [oldVersion] into the manifest of [package]'s segment and dates
/// both files in the past, so a rewrite shows in the modification time.
void ageSegment(String parent, String package) {
  final manifest = File(manifestFile(parent, package));
  manifest.writeAsStringSync(
    manifest.readAsStringSync().replaceFirst(
      _version,
      "generatorVersion: '$oldVersion'",
    ),
  );
  for (final f in [manifest, File(segmentFile(parent, package))]) {
    f.setLastModifiedSync(DateTime(2020));
  }
}

String versionIn(String manifest) => _version.firstMatch(read(manifest))![1]!;

DateTime modified(String path) => File(path).lastModifiedSync();

Future<ReflectionGenerationResult> segmentRun(
  String root, {
  bool checkOnly = false,
  bool force = false,
}) => generateReflection(
  projectRoot: root,
  targets: const [],
  options: ReflectionGenerationOptions(
    segment: true,
    checkOnly: checkOnly,
    force: force,
  ),
);

void main() {
  test('RGKEEP-1: an output whose bytes are the same is not written; '
      'forced it is [2026-12-10]', () {
    final dir = Directory.systemTemp.createTempSync('rgkeep_out_');
    try {
      final path = p.join(dir.path, 'a.reflection.dart');
      File(path)
        ..writeAsStringSync('same')
        ..setLastModifiedSync(DateTime(2020));
      expect(
        applyGeneratedOutput(
          outputPath: path,
          generatedSource: 'same',
          checkOnly: false,
        ),
        ReflectionFileOutcome.upToDate,
      );
      expect(modified(path), DateTime(2020));
      expect(
        applyGeneratedOutput(
          outputPath: path,
          generatedSource: 'same',
          checkOnly: false,
          force: true,
        ),
        ReflectionFileOutcome.generated,
      );
      expect(modified(path).isAfter(DateTime(2021)), isTrue);
      expect(
        applyGeneratedOutput(
          outputPath: path,
          generatedSource: 'other',
          checkOnly: false,
        ),
        ReflectionFileOutcome.generated,
      );
      expect(read(path), 'other');
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  group('segments of another generator version', () {
    late Directory dir;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('rgkeep_seg_');
      await setUpPackages(dir.path);
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('RGKEEP-2: the package\'s own segment, same code: both files kept, '
        'old version included, and --check is green [2026-12-10]', () async {
      final bottom = p.join(dir.path, 'link_bottom');
      ageSegment(dir.path, 'link_bottom');
      final library = read(segmentFile(dir.path, 'link_bottom'));
      final manifest = read(manifestFile(dir.path, 'link_bottom'));

      final result = await segmentRun(bottom);
      expect(result.failedCount, 0);
      expect(result.processedCount, 0);
      expect(read(segmentFile(dir.path, 'link_bottom')), library);
      expect(read(manifestFile(dir.path, 'link_bottom')), manifest);
      expect(versionIn(manifestFile(dir.path, 'link_bottom')), oldVersion);
      expect(modified(segmentFile(dir.path, 'link_bottom')), DateTime(2020));
      expect(modified(manifestFile(dir.path, 'link_bottom')), DateTime(2020));

      final check = await segmentRun(bottom, checkOnly: true);
      expect(check.staleFiles, isEmpty);
      expect(check.failedCount, 0);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('RGKEEP-3: a segment a seed links against, same code: kept, and the '
        'seed\'s --check is green [2026-12-10]', () async {
      final app = p.join(dir.path, 'link_app');
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
      ageSegment(dir.path, 'link_left');
      final manifest = read(manifestFile(dir.path, 'link_left'));

      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
      expect(read(manifestFile(dir.path, 'link_left')), manifest);
      expect(modified(segmentFile(dir.path, 'link_left')), DateTime(2020));

      final check = await generateSeed(app, 'main.dart', checkOnly: true);
      expect(check.staleFiles, isEmpty);
      expect(check.failedCount, 0);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('RGKEEP-4: a segment from the pub cache made by another generator '
        'version, same code: linked [2026-12-10]', () async {
      final app = p.join(dir.path, 'link_app');
      ageSegment(dir.path, 'link_right');
      expect(
        (await generateSeed(
          app,
          'main.dart',
          hosted: {'link_right'},
        )).failedCount,
        0,
      );
      final seed = read(p.join(app, 'bin', 'main.reflection.dart'));
      expect(seed, contains('link_right.reflection_segment.dart'));
      expect(classMirrors(seed), isNot(contains('Cat')));
      expect(modified(segmentFile(dir.path, 'link_right')), DateTime(2020));
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('RGKEEP-5: another generator version whose code differs: --check '
        'reports it, generation rewrites both files with the current version '
        '[2026-12-10]', () async {
      final bottom = p.join(dir.path, 'link_bottom');
      ageSegment(dir.path, 'link_bottom');
      final library = File(segmentFile(dir.path, 'link_bottom'));
      final fresh = library.readAsStringSync();
      library.writeAsStringSync('$fresh// emitted by the old generator\n');

      final check = await segmentRun(bottom, checkOnly: true);
      expect(check.staleFiles, isNotEmpty);

      expect((await segmentRun(bottom)).failedCount, 0);
      expect(library.readAsStringSync(), fresh);
      expect(
        versionIn(manifestFile(dir.path, 'link_bottom')),
        isNot(oldVersion),
      );
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('RGKEEP-6: --force rewrites every output and stamps the current '
        'version [2026-12-10]', () async {
      final bottom = p.join(dir.path, 'link_bottom');
      ageSegment(dir.path, 'link_bottom');
      expect((await segmentRun(bottom, force: true)).failedCount, 0);
      expect(
        versionIn(manifestFile(dir.path, 'link_bottom')),
        isNot(oldVersion),
      );
      expect(
        modified(segmentFile(dir.path, 'link_bottom')).isAfter(DateTime(2021)),
        isTrue,
      );

      final app = p.join(dir.path, 'link_app');
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
      final seed = p.join(app, 'bin', 'main.reflection.dart');
      File(seed).setLastModifiedSync(DateTime(2020));
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
      expect(modified(seed), DateTime(2020));
      expect(
        (await generateSeed(app, 'main.dart', force: true)).failedCount,
        0,
      );
      expect(modified(seed).isAfter(DateTime(2021)), isTrue);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('RGKEEP-7: --check with --force (buildkit forwards it to run the step '
        'anyway) judges the code, not the version stamp: a segment of another '
        'version with the same code is green, its own and a linked one, and '
        'nothing is written [2026-12-10]', () async {
      final bottom = p.join(dir.path, 'link_bottom');
      final app = p.join(dir.path, 'link_app');
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
      ageSegment(dir.path, 'link_bottom');
      ageSegment(dir.path, 'link_left');

      final own = await segmentRun(bottom, checkOnly: true, force: true);
      expect(own.staleFiles, isEmpty);
      expect(own.failedCount, 0);

      final linked = await generateSeed(
        app,
        'main.dart',
        checkOnly: true,
        force: true,
      );
      expect(linked.staleFiles, isEmpty);
      expect(linked.failedCount, 0);

      for (final package in ['link_bottom', 'link_left']) {
        expect(versionIn(manifestFile(dir.path, package)), oldVersion);
        expect(modified(segmentFile(dir.path, package)), DateTime(2020));
      }
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('RGKEEP-8: a generation run that regenerates a linked segment of '
        'another version with other code reports no STALE: the comparison '
        'that decides it is no verdict [2026-12-11]', () async {
      final app = p.join(dir.path, 'link_app');
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
      ageSegment(dir.path, 'link_left');
      final segment = File(segmentFile(dir.path, 'link_left'));
      segment.writeAsStringSync('${segment.readAsStringSync()}\n');

      final run = await Process.run(Platform.resolvedExecutable, [
        'run',
        p.join(Directory.current.path, 'bin', 'tom_reflection_generator.dart'),
        'bin/main.dart',
      ], workingDirectory: app);
      final output = '${run.stdout}${run.stderr}';
      expect(run.exitCode, 0, reason: output);
      expect(
        output,
        contains('Regenerating the reflection segment of link_left'),
      );
      expect(output, isNot(contains('STALE')));
      expect(versionIn(manifestFile(dir.path, 'link_left')), isNot(oldVersion));
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
