/// The first generation after a path dependency changes is current.
///
/// With the summary cache, a path dependency is read from its summary, keyed
/// by the content of its sources: a class added to it gives it a new key, so
/// the next run builds the summary from the new sources instead of reading
/// the old one. The test generates a project, adds a reflected class to its
/// path dependency, generates ONCE, and requires the class in the mirror —
/// and the mirror to equal the one an uncached run writes.
///
/// It builds a real project (`dart pub get --offline`) and real summaries. The
/// project lies in a temporary directory with no workspace above it, so its
/// summary cache is its own `.tom/` (ToolCacheLocator), removed with it.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

void main() {
  late Directory tempDir;
  late String app;
  late String contracts;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('path_dependency_edit_');
    contracts = p.join(tempDir.path, 'contracts');
    app = p.join(tempDir.path, 'app');
    _write(contracts, 'pubspec.yaml', '''
name: contracts
version: 1.0.0
publish_to: none
environment:
  sdk: ^3.0.0
dependencies:
  tom_reflection: 1.0.1
''');
    _write(contracts, 'lib/contracts.dart', '''
import 'package:tom_reflection/tom_reflection.dart';

export 'src/more.dart';

class ContractsReflection extends Reflection {
  const ContractsReflection() : super(invokingCapability, declarationsCapability);
}

const contractsReflection = ContractsReflection();

@contractsReflection
class Alpha {
  int count = 0;
}
''');
    _write(contracts, 'lib/src/more.dart', '// Filled in by the test.\n');
    _write(app, 'pubspec.yaml', '''
name: app
version: 1.0.0
publish_to: none
environment:
  sdk: ^3.0.0
dependencies:
  contracts:
    path: ../contracts
  tom_reflection: 1.0.1
''');
    _write(app, 'bin/main.dart', '''
import 'package:contracts/contracts.dart';

void main() => print(Alpha());
''');
    final pubGet = await Process.run('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: app);
    expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  });

  tearDownAll(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<String> generate({bool noCache = false}) async {
    final result = await generateReflection(
      projectRoot: app,
      targets: [p.join(app, 'bin', 'main.dart')],
      options: ReflectionGenerationOptions(noCache: noCache),
    );
    expect(result.failedCount, 0);
    // Written, or already current from an earlier run of the same
    // output (an unchanged output is not rewritten).
    expect(result.processedCount + result.upToDateCount, 1);
    return File(p.join(app, 'bin', 'main.reflection.dart')).readAsStringSync();
  }

  test(
    'a class added to a path dependency is in the first mirror after it',
    () async {
      final before = await generate();
      expect(before, contains("r'Alpha'"));
      expect(before, isNot(contains("r'Beta'")));

      _write(contracts, 'lib/src/more.dart', '''
import '../contracts.dart';

@contractsReflection
class Beta {
  String name = '';
}
''');

      final after = await generate();
      expect(after, contains("r'Beta'"));
      expect(await generate(noCache: true), after);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

void _write(String root, String relative, String content) {
  final file = File(p.join(root, relative));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}
