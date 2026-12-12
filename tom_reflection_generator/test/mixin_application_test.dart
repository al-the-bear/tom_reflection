/// The synthetic mixin application (`S with M` in `class C extends S with M`)
/// is an analyzer element of the generator's own (`MixinApplication`); every
/// member the generator asks of it must be implemented. A member it lacks
/// reaches `noSuchMethod`, which logs `[mixin_application.no_such_method]` as
/// SEVERE and answers null. `thisType` was one: 61 SEVERE diagnostics over the
/// workspace's reflection packages, 36 of them in tom_flutter_ui_forms'
/// segment (reflection tcextensionb51). Test IDs: RGMIX-1..2.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

void main() {
  final packageRoot = Directory.current.path;
  final fixture = p.join(
    packageRoot,
    'test',
    'fixtures',
    'mixin_application_fixture.dart',
  );
  final generated = p.join(
    packageRoot,
    'test',
    'fixtures',
    'mixin_application_fixture.reflection.dart',
  );

  late ReflectionGenerationResult result;

  setUpAll(() async {
    result = await generateReflection(
      projectRoot: packageRoot,
      targets: [fixture],
      options: const ReflectionGenerationOptions(noCache: true, force: true),
    );
    expect(result.failedCount, 0);
    expect(result.processedCount, 1);
  });

  tearDownAll(() {
    final file = File(generated);
    if (file.existsSync()) file.deleteSync();
  });

  test('RGMIX-1: the mixin applications are mirrored [2026-12-12]', () {
    final source = File(generated).readAsStringSync();
    expect(source, contains(".S with "));
    expect(source, contains(".M, "));
  });

  test('RGMIX-2: mirroring them asks the application for nothing it lacks: '
      'no SEVERE diagnostic [2026-12-12]', () {
    expect(
      result.severeCount,
      0,
      reason: 'a MixinApplication member reached noSuchMethod',
    );
  });
}
