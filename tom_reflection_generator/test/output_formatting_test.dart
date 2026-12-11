/// Every generated seed and segment is formatted (build_tom reflbin4).
///
/// The generator formats its output with dart_style (the formatter's latest
/// language version unless `REFLECTION_FORMATTER_LANGUAGE_VERSION` names
/// another), so a committed `*.reflection.dart` is formatted the moment it is
/// written. The `formatted` argument of
/// `GeneratorImplementation`'s build methods is deprecated and ignored: no
/// caller ever passed anything but `true`, and the build_runner builder's
/// `formatted` option was never read.
///
/// Test IDs: RGFMT-1..2.
library;

import 'dart:io';

import 'package:dart_style/dart_style.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

import 'support/libraries.dart';
import 'support/link_packages.dart';

/// [source] as `dart format` writes it for the newest language version.
String dartFormatted(String source) =>
    DartFormatter(languageVersion: DartFormatter.latestLanguageVersion)
        .format(source);

void main() {
  test('RGFMT-1: a seed is formatted, also when `formatted: false` is passed '
      '(the argument is ignored) [2026-12-11]', () async {
    final packageRoot = Directory.current.path;
    final fixture = p.join(
      packageRoot,
      'test',
      'fixtures',
      'summary_reflector_fixture.dart',
    );
    final resolver = await StandaloneLibraryResolver.create(
      packageRoot,
      targetFiles: [fixture],
    );
    try {
      final library = (await resolver.resolveFile(fixture))!;
      final visible = transitiveLibraries(library);
      const inputId = FileId(
        'tom_reflection_generator',
        'test/fixtures/summary_reflector_fixture.dart',
      );
      final outputId = inputId.changeExtension('.reflection.dart');

      Future<String> generate(bool formatted) =>
          GeneratorImplementation().buildMirrorLibrary(
            resolver,
            inputId,
            outputId,
            library,
            visible.cast(),
            // ignore: deprecated_member_use_from_same_package
            formatted,
            const [],
          );

      final asked = await generate(true);
      final notAsked = await generate(false);
      expect(asked, dartFormatted(asked));
      expect(notAsked, asked);
    } finally {
      resolver.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  group('generated files', () {
    late Directory dir;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('rgfmt_');
      await setUpPackages(dir.path);
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('RGFMT-2: the seed and the segments a run writes are dart '
        'format-clean [2026-12-11]', () async {
      final app = p.join(dir.path, 'link_app');
      expect((await generateSeed(app, 'main.dart', force: true)).failedCount, 0);
      final written = [
        p.join(app, 'bin', 'main.reflection.dart'),
        for (final package in libraryPackages) segmentFile(dir.path, package),
      ];
      for (final path in written) {
        final source = read(path);
        expect(source, dartFormatted(source), reason: '$path is not formatted');
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
