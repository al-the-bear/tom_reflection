/// A package's reflection segment and its manifest (`reflection_segment:
/// true`).
///
/// The fixture packages (`test/fixtures/segment_packages/`) are copied to a
/// temporary directory: `seg_base` with a reflector, a base class, a mixin
/// class, a constant and an annotation; `seg_app`, which extends, mixes in,
/// names the constant as a default value and carries the annotation, and adds
/// a second reflector and a whole-program reflector. Both get their segment
/// generated; `seg_app` also gets a whole-program seed for `bin/whole.dart`,
/// the reference the segments must answer like.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/src/version.versioner.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';
import 'package:yaml/yaml.dart';

final fixtures = p.join(
  Directory.current.path,
  'test',
  'fixtures',
  'segment_packages',
);

/// Copies the fixture packages under [parent] and resolves them offline.
Future<void> setUpPackages(String parent) async {
  for (final package in ['seg_base', 'seg_app']) {
    final target = Directory(p.join(parent, package))
      ..createSync(recursive: true);
    for (final entity in Directory(
      p.join(fixtures, package),
    ).listSync(recursive: true)) {
      final relative = p.relative(entity.path, from: p.join(fixtures, package));
      if (entity is File) {
        File(p.join(target.path, relative))
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(entity.readAsBytesSync());
      }
    }
    final pubGet = await Process.run('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: target.path);
    expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  }
}

Future<ReflectionGenerationResult> generateSegment(
  String project, {
  bool checkOnly = false,
}) => generateReflection(
  projectRoot: project,
  targets: const [],
  options: ReflectionGenerationOptions(segment: true, checkOnly: checkOnly),
);

String segmentOf(String project) =>
    File(segmentLibraryPath(project, p.basename(project))).readAsStringSync();

String manifestOf(String project) =>
    File(segmentManifestPath(project, p.basename(project))).readAsStringSync();

String linkedSeedOf(String app) =>
    File(p.join(app, 'bin', 'linked.reflection.dart')).readAsStringSync();

void main() {
  late Directory tempDir;
  late String base;
  late String app;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('segment_generation_');
    await setUpPackages(tempDir.path);
    base = p.join(tempDir.path, 'seg_base');
    app = p.join(tempDir.path, 'seg_app');
    for (final project in [base, app]) {
      final result = await generateSegment(project);
      expect(result.failedCount, 0);
      expect(result.processedCount, 1);
    }
    // The reference the segments are held against is a whole program: not
    // linked, or it would answer from the same segments it is compared with.
    final whole = await generateReflection(
      projectRoot: app,
      targets: [p.join(app, 'bin', 'whole.dart')],
      options: const ReflectionGenerationOptions(link: false),
    );
    expect(whole.failedCount, 0);
    // A seed linked against both segments: its own data holds only what no
    // segment does.
    final linked = await generateReflection(
      projectRoot: app,
      targets: [p.join(app, 'bin', 'linked.dart')],
      options: const ReflectionGenerationOptions(),
    );
    expect(linked.failedCount, 0);
  });

  tearDownAll(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('the segment library', () {
    test('holds only the classes of its package', () {
      // The class mirrors, by simple name: seg_app's classes and the mixin
      // application `Base with Greeting`, which belongs to the segment of the
      // class whose superclass it is (its mirror is typed by that superclass,
      // `NonGenericClassMirrorImpl<Base>`). No mirror of Base or Greeting.
      final mirrored = [
        for (final match in RegExp(
          r"ClassMirrorImpl<[^>]+>\(\s*r'([^']+)'",
        ).allMatches(segmentOf(app)))
          match[1]!,
      ];
      expect(mirrored, ['Child', 'Mixed', '.Base with .Greeting', 'Other']);
      expect(
        segmentOf(base).contains("r'Base'") &&
            segmentOf(base).contains("r'Greeting'"),
        isTrue,
      );
      // The mixin application is named for this segment.
      expect(
        segmentOf(app),
        contains("r.FakeType(r'..Base with .Greeting@seg_app')"),
      );
    });

    test('refers to the classes of other packages by Type', () {
      final segment = segmentOf(app);
      final baseImport = RegExp(
        r"import 'package:seg_base/seg_base.dart' as (prefix\d+);",
      ).firstMatch(segment)![1];
      expect(
        segment,
        contains(
          'externalTypes: <Type>[$baseImport.Base, $baseImport.Greeting]',
        ),
      );
    });

    test('lists no member a class inherits from another package', () {
      final segment = segmentOf(app);
      final methods = [
        for (final match in RegExp(
          r"r\.MethodMirrorImpl\(\s*r'([^']+)'",
        ).allMatches(segment))
          match[1]!,
      ];
      // Base's own `shared` and `count`, and Object's members Base lists, are
      // composed by the runtime from seg_base's segment.
      expect(methods, isNot(contains('shared')));
      expect(methods, isNot(contains('==')));
      expect(methods, containsAll(['hello', 'who', 'own']));
      // The mixin's members belong to the mixin application, here.
      expect(methods, contains('greet'));
    });

    test('raises no lint of its own place in lib/ (package imports)', () async {
      // The segment lives in lib/, where `prefer_relative_imports` asks for
      // relative imports of the package's own libraries; generated code
      // names them by their package URI.
      final options = File(p.join(base, 'analysis_options.yaml'));
      options.writeAsStringSync(
        'linter:\n  rules:\n    - prefer_relative_imports\n',
      );
      try {
        final result = await Process.run('dart', [
          'analyze',
          p.relative(segmentLibraryPath(base, 'seg_base'), from: base),
        ], workingDirectory: base);
        expect(
          '${result.stdout}${result.stderr}',
          isNot(contains('prefer_relative_imports')),
        );
      } finally {
        options.deleteSync();
      }
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('never initializes reflection; it exports the data', () {
      for (final project in [base, app]) {
        final segment = segmentOf(project);
        expect(segment, isNot(contains('initializeReflection')));
        expect(segment, isNot(contains('r.data =')));
        expect(segment, contains('final reflectionSegment = '));
        expect(segment, contains('reflectionSegmentMemberSymbols'));
        expect(
          segment,
          contains("const reflectionSegmentName = '${p.basename(project)}';"),
        );
      }
    });

    test('a whole-program reflector gets no segment', () {
      expect(segmentOf(app), isNot(contains('WholeReflector')));
      final manifest = loadYaml(manifestOf(app)) as YamlMap;
      expect((manifest['excludedReflectors'] as YamlMap).keys, [
        'package:seg_app/seg_app.dart#WholeReflector',
      ]);
    });
  });

  test('registered segments answer as the whole-program data does', () async {
    Future<String> run(String entry) async {
      final result = await Process.run('dart', [
        'run',
        entry,
      ], workingDirectory: app);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      // Lines end in `\r\n` on Windows; the tests expect `\n` on every host.
      return '${result.stdout}'.replaceAll('\r\n', '\n');
    }

    final segments = await run('bin/main.dart');
    expect(segments, await run('bin/whole.dart'));
    expect(
      segments,
      allOf([
        contains('child.shared=from base'),
        contains('child.shared.owner=Base'),
        contains('child.who.default=anonymous'),
        contains('child.who.metadata=who'),
        contains('child.tagged.metadata=tagged'),
        contains('mixed.greet=hi'),
        contains('mixed.hello=base'),
        contains('other.id=other'),
        contains('child.parent.reflectedType=Base'),
        contains('child.parent.type=Base'),
        contains('child.tags.reflectedType=List<String>'),
        contains('child.self.reflectedReturnType=Base'),
        // Defaults in exponent form, literal and through a constant of
        // another package.
        contains('child.scaled.defaults=0.001,25000000000.0,0.001,-0.001,1'),
        contains('tolerance.defaults=0.001,0.001,0.001'),
        contains('tolerance.values=0.001,0.001,0.001'),
      ]),
    );
    expect(await run('bin/linked.dart'), segments);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('the linked seed refers to the segments instead of holding their '
      'classes', () {
    final seed = linkedSeedOf(app);
    expect(
      seed,
      contains('package:seg_app/src/seg_app.reflection_segment.dart'),
    );
    expect(
      seed,
      contains('package:seg_base/src/seg_base.reflection_segment.dart'),
    );
  });

  test('a double literal is written as its value, not its source text', () {
    // An initializer read from an analyzer summary has only the value; with
    // the source text (`1e-3`, `1E-3`, `2.5e10`) a library analysed from
    // source and one read from a summary wrote different bytes.
    for (final generated in [segmentOf(base), segmentOf(app)]) {
      expect(generated, isNot(contains('1e-3')));
      expect(generated, isNot(contains('1E-3')));
      expect(generated, isNot(contains('2.5e10')));
    }
    expect(segmentOf(base), contains('0.001'));
    expect(segmentOf(app), contains('25000000000.0'));
    expect(segmentOf(app), contains('-0.001'));
    // Two prefix operators stay apart: `--1` would be a decrement.
    expect(segmentOf(app), contains('- -1'));
  });

  test('a seed is the same whether its dependencies come from summaries or '
      'from source', () async {
    // seg_app's whole-program seed holds seg_base's Tolerance, whose library
    // is read from the summary cache by default and from source without it:
    // what the cache holds differs between hosts and runs.
    final seed = File(p.join(app, 'bin', 'whole.reflection.dart'));
    final cached = seed.readAsStringSync();
    final fromSource = await generateReflection(
      projectRoot: app,
      targets: [p.join(app, 'bin', 'whole.dart')],
      options: const ReflectionGenerationOptions(
        link: false,
        noCache: true,
        force: true,
      ),
    );
    expect(fromSource.failedCount, 0);
    expect(seed.readAsStringSync(), cached);
    expect(cached, contains('0.001'));
  }, timeout: const Timeout(Duration(minutes: 3)));

  group('the manifest', () {
    test('records the fingerprint and reads back as written', () {
      final manifest = loadYaml(manifestOf(app)) as YamlMap;
      expect(manifest['formatVersion'], segmentManifestFormatVersion);
      expect(manifest['package'], 'seg_app');
      expect(manifest['segment'], 'lib/src/seg_app.reflection_segment.dart');
      expect(manifest['generatorVersion'], ReflectionGenVersionInfo.version);
      expect(manifest['runtimeVersion'], '1.1.0');
      expect(
        manifest['sourcesHash'],
        segmentSourcesHash(app, segmentSourceFiles(app)),
      );

      final foreign = manifest['foreignDeclarations'] as YamlMap;
      expect(
        foreign.keys,
        containsAll([
          'mixin package:seg_base/seg_base.dart#Greeting',
          'constant package:seg_base/seg_base.dart#defaultName',
          'constructor package:seg_base/seg_base.dart#Marker',
        ]),
      );
      final lines = (foreign.keys.cast<String>().toList()..sort())
          .map((key) => '$key ${foreign[key]}')
          .join('\n');
      expect(
        manifest['foreignDeclarationsHash'],
        sha256.convert(utf8.encode(lines)).toString(),
      );

      final reflectors = {
        for (final entry in manifest['reflectors'] as YamlList)
          (entry as YamlMap)['reflector']: entry,
      };
      expect(reflectors.keys, [
        'package:seg_app/seg_app.dart#SecondReflector',
        'package:seg_base/seg_base.dart#SegReflector',
      ]);
      final seg = reflectors['package:seg_base/seg_base.dart#SegReflector']!;
      expect(seg['classes'], [
        'package:seg_app/seg_app.dart#..Base with .Greeting',
        'package:seg_app/seg_app.dart#Child',
        'package:seg_app/seg_app.dart#Mixed',
      ]);
      expect(seg['foreignTypes'], [
        'package:seg_base/seg_base.dart#Base',
        'package:seg_base/seg_base.dart#Greeting',
      ]);
      final capabilities = (seg['capabilities'] as YamlList).cast<String>();
      expect(capabilities, contains('DeclarationsCapability'));
      expect(
        seg['capabilitiesHash'],
        sha256.convert(utf8.encode(capabilities.join('\n'))).toString(),
      );
    });

    // reflection rfxseg1: the segment refers to a generic annotation class of
    // another package instantiated (`Tagged<dynamic>`); the link check finds
    // it as declared (`Tagged<T>`). Hashed differently, the segment was stale
    // in every program linking it, also right after regenerating it.
    test('a generic annotation class of another package: the link is '
        'current, and a change of its constructor makes it stale', () async {
      final copy = Directory.systemTemp.createTempSync('segment_generic_');
      try {
        await setUpPackages(copy.path);
        final copyBase = p.join(copy.path, 'seg_base');
        final copyApp = p.join(copy.path, 'seg_app');
        for (final project in [copyBase, copyApp]) {
          expect((await generateSegment(project)).failedCount, 0);
        }
        final manifest = loadYaml(manifestOf(copyApp)) as YamlMap;
        expect(
          (manifest['foreignDeclarations'] as YamlMap).keys,
          contains('constructor package:seg_base/seg_base.dart#Tagged'),
        );
        Future<ReflectionGenerationResult> linkSeed({bool check = false}) =>
            generateReflection(
              projectRoot: copyApp,
              targets: [p.join(copyApp, 'bin', 'linked.dart')],
              options: ReflectionGenerationOptions(checkOnly: check),
            );
        expect((await linkSeed()).failedCount, 0);
        final current = await linkSeed(check: true);
        expect(current.staleFiles, isEmpty);

        final library = File(p.join(copyBase, 'lib', 'seg_base.dart'));
        library.writeAsStringSync(
          library.readAsStringSync().replaceFirst(
            "const Tagged({this.label = ''});",
            "const Tagged({this.label = '', this.weight = 0});\n\n"
                '  final int weight;',
          ),
        );
        // seg_app's own sources are unchanged: its segment is stale because
        // the constructor it relies on changed.
        final changed = await linkSeed(check: true);
        expect(
          changed.staleFiles,
          contains('lib/src/seg_app.reflection_segment.dart'),
          reason: '${changed.staleFiles}',
        );
      } finally {
        copy.deleteSync(recursive: true);
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a changed foreign constant changes the fingerprint', () async {
      final copy = Directory.systemTemp.createTempSync('segment_foreign_');
      try {
        await setUpPackages(copy.path);
        final copyBase = p.join(copy.path, 'seg_base');
        final copyApp = p.join(copy.path, 'seg_app');
        final library = File(p.join(copyBase, 'lib', 'seg_base.dart'));
        library.writeAsStringSync(
          library.readAsStringSync().replaceFirst(
            "const defaultName = 'anonymous';",
            "const defaultName = 'nobody';",
          ),
        );
        expect((await generateSegment(copyApp)).failedCount, 0);
        final before = loadYaml(manifestOf(app)) as YamlMap;
        final after = loadYaml(manifestOf(copyApp)) as YamlMap;
        // seg_app's own sources did not change; what it relies on did.
        expect(after['sourcesHash'], before['sourcesHash']);
        expect(
          after['foreignDeclarationsHash'],
          isNot(before['foreignDeclarationsHash']),
        );
      } finally {
        copy.deleteSync(recursive: true);
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('determinism', () {
    test('a second run writes the same bytes', () async {
      final segment = segmentOf(app);
      final manifest = manifestOf(app);
      expect((await generateSegment(app)).failedCount, 0);
      expect(segmentOf(app), segment);
      expect(manifestOf(app), manifest);
      final seed = linkedSeedOf(app);
      final again = await generateReflection(
        projectRoot: app,
        targets: [p.join(app, 'bin', 'linked.dart')],
        options: const ReflectionGenerationOptions(force: true),
      );
      expect(again.failedCount, 0);
      expect(linkedSeedOf(app), seed);
    });

    // The location's folder names `.dart`: only a file's extension is
    // replaced by the output's.
    test('another checkout location writes the same bytes', () async {
      final copy = Directory.systemTemp.createTempSync('segment_elsewhere_');
      try {
        await setUpPackages(
          p.join(copy.path, 'deeper', 'with.dart.folder', 'path'),
        );
        for (final package in ['seg_base', 'seg_app']) {
          final project = p.join(
            copy.path,
            'deeper',
            'with.dart.folder',
            'path',
            package,
          );
          expect((await generateSegment(project)).failedCount, 0);
          final original = package == 'seg_app' ? app : base;
          expect(segmentOf(project), segmentOf(original), reason: package);
          expect(manifestOf(project), manifestOf(original), reason: package);
        }
        final elsewhere = p.join(
          copy.path,
          'deeper',
          'with.dart.folder',
          'path',
          'seg_app',
        );
        final linked = await generateReflection(
          projectRoot: elsewhere,
          targets: [p.join(elsewhere, 'bin', 'linked.dart')],
          options: const ReflectionGenerationOptions(),
        );
        expect(linked.failedCount, 0);
        expect(linkedSeedOf(elsewhere), linkedSeedOf(app));
      } finally {
        copy.deleteSync(recursive: true);
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  // Run with TOM_SEGMENT_DIGESTS=1 on two hosts and compare the lines: the
  // outputs must be byte-identical across hosts (reflection reflseghost1).
  test('prints the outputs\' digests for a comparison across hosts', () {
    final files = {
      'seg_base segment': segmentLibraryPath(base, 'seg_base'),
      'seg_base manifest': segmentManifestPath(base, 'seg_base'),
      'seg_app segment': segmentLibraryPath(app, 'seg_app'),
      'seg_app manifest': segmentManifestPath(app, 'seg_app'),
      'seg_app linked seed': p.join(app, 'bin', 'linked.reflection.dart'),
    };
    for (final entry in files.entries) {
      final digest = sha256.convert(File(entry.value).readAsBytesSync());
      if (Platform.environment['TOM_SEGMENT_DIGESTS'] == '1') {
        print('DIGEST ${entry.key}: $digest');
      }
      expect(digest.toString(), hasLength(64));
    }
  });

  // reflection openrefl2: the linker regenerated a stale own segment while
  // linking the seed, the segment step then found it current, and the run
  // said `0 generated` although it had written the segment.
  test('a segment the linker regenerated counts once as generated', () async {
    final copy = Directory.systemTemp.createTempSync('segment_linked_write_');
    try {
      await setUpPackages(copy.path);
      final project = p.join(copy.path, 'seg_app');
      final seed = p.join(project, 'bin', 'linked.dart');
      Future<ReflectionGenerationResult> run() => generateReflection(
        projectRoot: project,
        targets: [seed],
        options: const ReflectionGenerationOptions(segment: true),
      );
      for (final package in ['seg_base', 'seg_app']) {
        final first = await generateSegment(p.join(copy.path, package));
        expect(first.failedCount, 0, reason: package);
      }
      expect((await run()).failedCount, 0);

      // A doc comment: the segment's sources change, its code and the
      // seed's do not.
      final library = File(p.join(project, 'lib', 'seg_app.dart'));
      library.writeAsStringSync(
        library.readAsStringSync().replaceFirst(
          '/// The application package of the segment fixture.',
          '/// The application package of the segment fixture, edited.',
        ),
      );
      final written = await run();
      expect(written.failedCount, 0);
      expect(written.processedCount, 1, reason: 'the segment, once');
      expect(written.upToDateCount, 1, reason: 'the seed');

      final again = await run();
      expect(again.processedCount, 0);
      expect(again.upToDateCount, 2);
    } finally {
      copy.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  group('--check', () {
    test('a segment of the current sources is up to date', () async {
      final result = await generateSegment(app, checkOnly: true);
      expect(result.staleCount, 0);
      expect(result.upToDateCount, 1);
    });

    test('a changed source makes segment and manifest stale', () async {
      final library = File(p.join(app, 'lib', 'seg_app.dart'));
      final original = library.readAsStringSync();
      try {
        library.writeAsStringSync(
          original.replaceFirst(
            "String id() => 'other';",
            "String id() => 'other';\n  String added() => 'new';",
          ),
        );
        final result = await generateSegment(app, checkOnly: true);
        expect(result.staleFiles, [
          'lib/src/seg_app.reflection_segment.dart',
          'lib/src/seg_app.reflection_segment.manifest.yaml',
        ]);
      } finally {
        library.writeAsStringSync(original);
      }
    });

    test('a missing segment is stale', () async {
      final segment = File(segmentLibraryPath(app, 'seg_app'));
      final content = segment.readAsStringSync();
      segment.deleteSync();
      try {
        final result = await generateSegment(app, checkOnly: true);
        expect(result.staleFiles, ['lib/src/seg_app.reflection_segment.dart']);
      } finally {
        segment.writeAsStringSync(content);
      }
    });
  });
}
