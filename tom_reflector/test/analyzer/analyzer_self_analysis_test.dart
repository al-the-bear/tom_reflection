import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/analyzer_comparison.dart';

void main() {
  group('TomAnalyzer', () {
    group('self analysis json', () {
      // The analysis and the comparison each resolve every library of the
      // package: about a minute each on an idle machine (tom_reflector, 90
      // libraries), several times that while the suite's other files analyze
      // in parallel, where 5 minutes was exceeded (reflection rfxflaky1).
      test(
        'should contain all analyzer elements from the package',
        timeout: const Timeout(Duration(minutes: 10)),
        () async {
          final rootPath = _findTomReflectorRoot();
          final barrelPath = p.join(rootPath, 'lib', 'tom_reflector.dart');

          await compareAnalyzerToJson(
            rootPath: rootPath,
            barrelPath: barrelPath,
            packageName: 'tom_reflector',
          );
        },
      );
    });
  });
}

String _findTomReflectorRoot() {
  var current = Directory.current;
  while (true) {
    final pubspec = File(p.join(current.path, 'pubspec.yaml'));
    if (pubspec.existsSync() &&
        pubspec.readAsStringSync().contains('name: tom_reflector')) {
      return current.path;
    }
    final parent = current.parent;
    if (parent.path == current.path) {
      throw StateError('Unable to locate tom_reflector package root.');
    }
    current = parent;
  }
}
