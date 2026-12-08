/// Each library is resolved once per run.
///
/// The generator asks for the AST of one element at a time. Resolving the
/// declaring library again for each request was about 90 % of a generation
/// run (the tom_core Flutter sample: 201 libraries resolved 21,136 times for
/// `_getDeclarationAst`, 226 resolved 17,262 times for `_getResolvedLibrary`;
/// reflection_optimization.md § 6.1.1). These tests hold both memos: the
/// resolver's, which `astNodeFor` and `libraryFor` use, and the generator's,
/// in front of `_getResolvedLibrary`.
library;

import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/src/timing/generation_timings.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

void main() {
  final packageRoot = Directory.current.path;
  final fixture = p.join(packageRoot, 'test', 'fixtures', 'timings_fixture.dart');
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
    'astNodeFor answers two elements of one library from one resolution',
    () async {
      final resolver = await StandaloneLibraryResolver.create(
        packageRoot,
        targetFiles: [fixture],
      );
      try {
        final library = (await resolver.resolveFile(fixture))!;
        final order = library.classes.firstWhere((c) => c.name == 'Order');
        final label = library.classes.firstWhere((c) => c.name == 'Label');

        final orderNode = await resolver.astNodeFor(
          order.firstFragment,
          resolve: true,
        );
        final labelNode = await resolver.astNodeFor(
          label.firstFragment,
          resolve: true,
        );

        expect(orderNode, isA<ClassDeclaration>());
        expect(labelNode, isA<ClassDeclaration>());
        // A second resolution builds a new AST; the same root means the
        // library was resolved once.
        expect(identical(orderNode!.root, labelNode!.root), isTrue);

        // `libraryFor` takes the same resolution.
        final fileId = (await resolver.fileIdForElement(library))!;
        final viaLibraryFor = await resolver.libraryFor(fileId);
        expect(identical(viaLibraryFor, library), isTrue);
      } finally {
        resolver.dispose();
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    'a generation run resolves each library once in _getResolvedLibrary',
    () async {
      final timings = GenerationTimings.forProject(packageRoot);
      final result = await timings.run(
        () => generateReflection(projectRoot: packageRoot, targets: [fixture]),
      );
      expect(result.failedCount, 0);
      expect(result.processedCount, 1);

      final lookup = timings.lookups[TimingLookup.resolvedLibrary]!;
      final resolutions = timings.phases[TimingPhase.resolvedLibraryLookup]!;
      // The generator asks more than once per library ...
      expect(lookup.calls, greaterThan(lookup.libraries.length));
      // ... and each library is resolved once.
      expect(resolutions.calls, lookup.libraries.length);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
