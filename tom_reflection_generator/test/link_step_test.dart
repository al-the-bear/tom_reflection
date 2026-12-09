/// The link step: a program's seed reuses the reflection segments of the
/// packages it reaches and holds only the rest.
///
/// The fixture (`test/fixtures/link_packages/`) is a chain `link_bottom` <-
/// `link_left` <- `link_app` and a diamond (`link_right` also extends the
/// bottom's class, and the app reaches both sides). The three library
/// packages have segments; the app's `bin/main.dart` gets a linked seed and
/// `bin/whole.dart` the whole-program reference (`link: false`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

final fixtures = p.join(
  Directory.current.path,
  'test',
  'fixtures',
  'link_packages',
);
const libraryPackages = ['link_bottom', 'link_left', 'link_right'];

/// Copies the fixture packages under [parent], resolves them offline, and
/// (with [segments]) generates the library packages' segments.
Future<void> setUpPackages(String parent, {bool segments = true}) async {
  for (final package in [...libraryPackages, 'link_app']) {
    final source = p.join(fixtures, package);
    for (final entity in Directory(source).listSync(recursive: true)) {
      if (entity is File) {
        File(p.join(parent, package, p.relative(entity.path, from: source)))
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(entity.readAsBytesSync());
      }
    }
    final pubGet = await Process.run('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: p.join(parent, package));
    expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  }
  if (!segments) return;
  for (final package in libraryPackages) {
    final result = await generateReflection(
      projectRoot: p.join(parent, package),
      targets: const [],
      options: const ReflectionGenerationOptions(segment: true),
    );
    expect(result.failedCount, 0, reason: package);
  }
}

Future<ReflectionGenerationResult> generateSeed(
  String app,
  String entry, {
  bool link = true,
  bool checkOnly = false,
  Set<String> hosted = const {},
}) => generateReflection(
  projectRoot: app,
  targets: [p.join(app, 'bin', entry)],
  options: ReflectionGenerationOptions(
    link: link,
    checkOnly: checkOnly,
    hostedPackagesForTesting: hosted,
  ),
);

String read(String path) => File(path).readAsStringSync();

String segmentFile(String parent, String package) =>
    segmentLibraryPath(p.join(parent, package), package);

String manifestFile(String parent, String package) =>
    segmentManifestPath(p.join(parent, package), package);

Future<String> run(String app, String entry) async {
  final result = await Process.run('dart', [
    'run',
    'bin/$entry',
  ], workingDirectory: app);
  expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  return '${result.stdout}';
}

/// The simple names of the class mirrors a generated file holds.
List<String> classMirrors(String source) => [
  for (final match in RegExp(
    r"ClassMirrorImpl<[^>]+>\(\s*r'([^']+)'",
  ).allMatches(source))
    match[1]!,
];

void main() {
  test('a program without segments: linking changes nothing', () async {
    final dir = Directory.systemTemp.createTempSync('link_none_');
    try {
      await setUpPackages(dir.path, segments: false);
      final app = p.join(dir.path, 'link_app');
      final seed = p.join(app, 'bin', 'main.reflection.dart');
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
      final linked = read(seed);
      expect(
        (await generateSeed(app, 'main.dart', link: false)).failedCount,
        0,
      );
      expect(linked, read(seed));
      expect(linked, isNot(contains('registerReflectionData')));
    } finally {
      dir.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  group('a chain of three packages and a diamond', () {
    late Directory dir;
    late String app;

    setUpAll(() async {
      dir = Directory.systemTemp.createTempSync('link_chain_');
      await setUpPackages(dir.path);
      app = p.join(dir.path, 'link_app');
      expect(
        (await generateSeed(app, 'whole.dart', link: false)).failedCount,
        0,
      );
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
    });

    tearDownAll(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('the seed holds only what no segment holds', () {
      final seed = read(p.join(app, 'bin', 'main.reflection.dart'));
      // The program's own class, and Object: covered (superclass
      // quantifier), referred to by the bottom segment, held by none.
      expect(classMirrors(seed), ['Puppy', 'Object']);
      expect(
        classMirrors(read(p.join(app, 'bin', 'whole.reflection.dart'))),
        containsAll(['Animal', 'Dog', 'Cat', 'Puppy', 'Object']),
      );
    });

    test('initializeReflection registers each segment once, then the seed', () {
      final seed = read(p.join(app, 'bin', 'main.reflection.dart'));
      for (final package in libraryPackages) {
        expect(
          RegExp(
            "import 'package:$package/src/$package"
            r".reflection_segment.dart'\s+as segment\d;",
          ).allMatches(seed),
          hasLength(1),
          reason: package,
        );
      }
      final registrations = RegExp(
        r'segment: (segment\d\.reflectionSegmentName|'
        "'[^']+')",
      ).allMatches(seed).map((m) => m[1]).toList();
      // The program's own data first: discovery walks annotatedClasses in
      // registration order.
      expect(registrations, [
        "'link_app:bin/main.dart'",
        'segment0.reflectionSegmentName',
        'segment1.reflectionSegmentName',
        'segment2.reflectionSegmentName',
      ]);
    });

    test('the linked program answers as the whole program does', () async {
      final linked = await run(app, 'main.dart');
      expect(linked, await run(app, 'whole.dart'));
      expect(
        linked,
        allOf([
          contains('annotatedClasses=Animal,Cat,Dog,Object,Puppy\n'),
          contains('annotatedClasses.first=Puppy\n'),
          contains('Puppy.sound.owner=Dog'),
          contains('Puppy.name=animal'),
          contains('Cat.sound=meow'),
          contains('Animal.superclass=Object'),
          contains('Puppy.pal.reflectedType=Dog'),
          contains('Puppy.pal.type=Dog'),
          contains('Puppy.toys.reflectedType=List<String>'),
          contains('Puppy.mother.reflectedReturnType=Animal'),
        ]),
      );
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('--check finds the seed and the segments up to date', () async {
      final result = await generateSeed(app, 'main.dart', checkOnly: true);
      expect(result.staleCount, 0);
      expect(result.upToDateCount, 1);
    });
  });

  test('a member added to the bottom regenerates only its segment', () async {
    final dir = Directory.systemTemp.createTempSync('link_bottom_');
    try {
      await setUpPackages(dir.path);
      final app = p.join(dir.path, 'link_app');
      final seedPath = p.join(app, 'bin', 'main.reflection.dart');
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
      final before = {
        for (final package in libraryPackages)
          package: read(segmentFile(dir.path, package)),
        for (final package in libraryPackages)
          '$package manifest': read(manifestFile(dir.path, package)),
        'seed': read(seedPath),
      };

      final bottom = File(
        p.join(dir.path, 'link_bottom', 'lib', 'link_bottom.dart'),
      );
      bottom.writeAsStringSync(
        bottom.readAsStringSync().replaceFirst(
          "String name() => 'animal';",
          "String name() => 'animal';\n\n  String extra() => 'extra';",
        ),
      );
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);

      expect(
        read(segmentFile(dir.path, 'link_bottom')),
        isNot(before['link_bottom']),
      );
      expect(read(segmentFile(dir.path, 'link_bottom')), contains("r'extra'"));
      for (final package in ['link_left', 'link_right']) {
        expect(read(segmentFile(dir.path, package)), before[package]);
        expect(
          read(manifestFile(dir.path, package)),
          before['$package manifest'],
        );
      }
      expect(read(seedPath), before['seed']);
      // The new member reaches the classes of the other segments and the
      // seed's own, composed by the runtime.
      final report = await run(app, 'main.dart');
      expect(
        report,
        contains(
          'Puppy.members===,extra,fetch,hashCode,mother,name,noSuchMethod,'
          'pal,pal=,play,runtimeType,sound,toString,toys,toys=',
        ),
      );
      expect(
        report,
        contains(
          'Cat.members===,extra,hashCode,name,noSuchMethod,runtimeType,'
          'sound,toString',
        ),
      );
    } finally {
      dir.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test(
    'a changed reflector makes the segments depending on it stale',
    () async {
      final dir = Directory.systemTemp.createTempSync('link_caps_');
      try {
        await setUpPackages(dir.path);
        final app = p.join(dir.path, 'link_app');
        final left = read(segmentFile(dir.path, 'link_left'));
        final bottom = File(
          p.join(dir.path, 'link_bottom', 'lib', 'link_bottom.dart'),
        );
        bottom.writeAsStringSync(
          bottom.readAsStringSync().replaceFirst(
            '        reflectedTypeCapability,\n',
            '',
          ),
        );
        // link_left's own sources did not change, but the reflector its
        // segment was generated for did: found against the program.
        expect((await generateSeed(app, 'main.dart')).failedCount, 0);
        expect(read(segmentFile(dir.path, 'link_left')), isNot(left));
        expect(await run(app, 'main.dart'), contains('Puppy.sound.owner=Dog'));
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'a stale segment from the pub cache is left out, its classes seeded',
    () async {
      final dir = Directory.systemTemp.createTempSync('link_hosted_');
      try {
        await setUpPackages(dir.path);
        final app = p.join(dir.path, 'link_app');
        final right = File(
          p.join(dir.path, 'link_right', 'lib', 'link_right.dart'),
        );
        right.writeAsStringSync(
          right.readAsStringSync().replaceFirst("'meow'", "'purr'"),
        );
        final staleSegment = read(segmentFile(dir.path, 'link_right'));
        expect(
          (await generateSeed(
            app,
            'main.dart',
            hosted: {'link_right'},
          )).failedCount,
          0,
        );
        // Not regenerated: a hosted package is not ours to write.
        expect(read(segmentFile(dir.path, 'link_right')), staleSegment);
        final seed = read(p.join(app, 'bin', 'main.reflection.dart'));
        expect(seed, isNot(contains('link_right.reflection_segment.dart')));
        expect(classMirrors(seed).toSet(), {'Cat', 'Puppy', 'Object'});
        final report = await run(app, 'main.dart');
        expect(report, contains('Cat.sound=purr'));
        expect(
          report,
          contains('annotatedClasses=Animal,Cat,Dog,Object,Puppy\n'),
        );
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'a whole-program reflector is generated in full into a linked seed',
    () async {
      // The fixture of segment_generation_test.dart: seg_app has a reflector
      // with subtypeQuantifyCapability (`WholeReflector`, on `Whole`).
      final dir = Directory.systemTemp.createTempSync('link_whole_');
      try {
        final source = p.join(
          Directory.current.path,
          'test',
          'fixtures',
          'segment_packages',
        );
        for (final package in ['seg_base', 'seg_app']) {
          for (final entity in Directory(
            p.join(source, package),
          ).listSync(recursive: true)) {
            if (entity is File) {
              File(
                  p.join(
                    dir.path,
                    package,
                    p.relative(entity.path, from: p.join(source, package)),
                  ),
                )
                ..parent.createSync(recursive: true)
                ..writeAsBytesSync(entity.readAsBytesSync());
            }
          }
          final pubGet = await Process.run('dart', [
            'pub',
            'get',
            '--offline',
          ], workingDirectory: p.join(dir.path, package));
          expect(pubGet.exitCode, 0, reason: '${pubGet.stderr}');
        }
        for (final package in ['seg_base', 'seg_app']) {
          final result = await generateReflection(
            projectRoot: p.join(dir.path, package),
            targets: const [],
            options: const ReflectionGenerationOptions(segment: true),
          );
          expect(result.failedCount, 0);
        }
        final app = p.join(dir.path, 'seg_app');
        expect((await generateSeed(app, 'whole.dart')).failedCount, 0);
        final seed = read(p.join(app, 'bin', 'whole.reflection.dart'));
        expect(seed, contains('registerReflectionData'));
        // No class of seg_base's or seg_app's segment is held twice; the
        // whole-program reflector's class is held here, in full.
        expect(classMirrors(seed), ['Whole']);
        expect(seed, contains('const prefix'));
        expect(seed, contains('WholeReflector()'));
        // Linked, the program answers as registering both segments by hand
        // (bin/main.dart) does.
        expect(await run(app, 'whole.dart'), await run(app, 'main.dart'));
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('--check reports a stale segment and leaves it', () async {
    final dir = Directory.systemTemp.createTempSync('link_check_');
    try {
      await setUpPackages(dir.path);
      final app = p.join(dir.path, 'link_app');
      expect((await generateSeed(app, 'main.dart')).failedCount, 0);
      final left = File(p.join(dir.path, 'link_left', 'lib', 'link_left.dart'));
      left.writeAsStringSync(
        left.readAsStringSync().replaceFirst("'ball'", "'stick'"),
      );
      final segment = read(segmentFile(dir.path, 'link_left'));
      final result = await generateSeed(app, 'main.dart', checkOnly: true);
      expect(result.staleFiles, [
        '../link_left/lib/src/link_left.reflection_segment.dart',
        '../link_left/lib/src/link_left.reflection_segment.manifest.yaml',
      ]);
      expect(read(segmentFile(dir.path, 'link_left')), segment);
    } finally {
      dir.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
