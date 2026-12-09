/// A reflector whose library comes from an analyzer summary.
///
/// With the summary cache, a hosted package (e.g. `tom_core_kernel_base`,
/// which declares `tomReflector`) is read from its summary: its elements have
/// no source AST. The generator read a reflector's capabilities from its
/// constructor's superinitializer in the AST and failed with a cast error for
/// such a reflector. It now reads them from a constant instance of the
/// reflector instead. The test runs the generator over a fixture twice — with
/// the resolver as it is, and with one that withholds the reflectors'
/// constructor ASTs as a summary does — and requires the same output.
library;

import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

void main() {
  final packageRoot = Directory.current.path;
  final fixture = p.join(
    packageRoot,
    'test',
    'fixtures',
    'summary_reflector_fixture.dart',
  );

  test('capabilities of a reflector without a source AST match those read from '
      'its source', () async {
    final resolver = await StandaloneLibraryResolver.create(
      packageRoot,
      targetFiles: [fixture],
    );
    try {
      final library = (await resolver.resolveFile(fixture))!;
      final visible = _transitiveLibraries(library);
      const inputId = FileId(
        'tom_reflection_generator',
        'test/fixtures/summary_reflector_fixture.dart',
      );
      final outputId = inputId.changeExtension('.reflection.dart');

      Future<String> generate(LibraryResolver using) =>
          GeneratorImplementation().buildMirrorLibrary(
            using,
            inputId,
            outputId,
            library,
            visible.cast(),
            true,
            const [],
          );

      final fromSource = await generate(resolver);
      final withoutAst = _ReflectorAstWithheld(resolver);
      final fromInstance = await generate(withoutAst);

      // The fallback was taken: the reflectors' ASTs were asked for and
      // withheld.
      expect(
        withoutAst.withheld,
        containsAll([
          'VarargsReflection',
          'ListReflection',
          'UnusedReflection',
        ]),
      );
      expect(fromInstance, fromSource);
      // The capabilities were read, not left empty: the name pattern
      // limits the invokable members of `Order` to `describe`.
      expect(fromSource, contains('r\'describe\''));
      expect(fromSource, isNot(contains('r\'hidden\'')));
    } finally {
      resolver.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// The libraries [entryPoint] reaches by imports and exports, as the
/// generation pipeline passes them to the generator.
List<LibraryElement> _transitiveLibraries(LibraryElement entryPoint) {
  final libraries = <LibraryElement>[entryPoint];
  final seen = <String>{entryPoint.identifier};
  final toProcess = [entryPoint];
  while (toProcess.isNotEmpty) {
    final library = toProcess.removeLast();
    for (final next in [
      ...library.firstFragment.importedLibraries,
      ...library.exportedLibraries,
    ]) {
      if (seen.add(next.identifier)) {
        libraries.add(next);
        toProcess.add(next);
      }
    }
  }
  return libraries;
}

/// Answers as [_inner] does, except that the constructor of a reflector class
/// (a direct subclass of `Reflection`) has no AST, as for a class read from an
/// analyzer summary.
class _ReflectorAstWithheld implements LibraryResolver {
  _ReflectorAstWithheld(this._inner);

  final LibraryResolver _inner;

  /// The reflector classes whose constructor AST was asked for.
  final withheld = <String>{};

  @override
  Future<AstNode?> astNodeFor(Fragment fragment, {bool resolve = false}) {
    final element = fragment.element;
    if (element is ConstructorElement &&
        element.enclosingElement.supertype?.element.name == 'Reflection') {
      withheld.add(element.enclosingElement.name!);
      return Future.value();
    }
    return _inner.astNodeFor(fragment, resolve: resolve);
  }

  @override
  Future<FileId?> fileIdForElement(LibraryElement library) =>
      _inner.fileIdForElement(library);

  @override
  Future<bool> isImportable(LibraryElement library, FileId fromFile) =>
      _inner.isImportable(library, fromFile);

  @override
  Future<List<LibraryElement>> get libraries => _inner.libraries;

  @override
  Future<LibraryElement> libraryFor(FileId fileId) => _inner.libraryFor(fileId);

  @override
  Future<LibraryElement?> resolveFile(String filePath) =>
      _inner.resolveFile(filePath);
}
