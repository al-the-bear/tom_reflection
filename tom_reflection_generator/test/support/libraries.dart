/// Library helpers shared by the tests that drive the generator directly.
library;

import 'package:analyzer/dart/element/element.dart';

/// The libraries [entryPoint] reaches by imports and exports, as the
/// generation pipeline passes them to the generator.
List<LibraryElement> transitiveLibraries(LibraryElement entryPoint) {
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
