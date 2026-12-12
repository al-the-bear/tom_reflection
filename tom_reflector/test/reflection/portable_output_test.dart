/// Generated code names no path of the machine that generated it: a library
/// outside `lib/` (an entry point under test/, bin/ or example/) is imported
/// relative to the generated file, so the same fixture gives the same bytes
/// in any checkout on any host (reflection sce57).
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflector/src/reflection/generator/reflection_generator.dart';

/// File URIs and quoted absolute paths: `file:/`, `'/Users/...`, `'C:\...`,
/// `'C:/...` (a quoted `/` alone is the operator's name).
final _absolutePath = RegExp(r"""(file:/|['"](/[\w.~-]|[A-Za-z]:[\\/]))""");

void main() {
  final fixture = File(
    p.join('test', 'reflection', 'fixtures', 'sample_models.dart'),
  );
  // Inside the package, so the generated file resolves package:tom_reflector
  // like the package's own files; in .dart_tool/, a hidden folder the
  // analysis of the package skips, so the tests that analyze the whole
  // package never see it come and go (reflection rfxflaky1).
  final scratch = Directory(
    p.join('.dart_tool', 'tom_reflector_scan_tmp', 'portable_output'),
  );

  /// Copies the fixture to [folder] (under [scratch]) and generates its
  /// reflection without a workspace root; answers the generated code.
  Future<String> generateIn(String folder) async {
    final dir = Directory(p.join(scratch.path, folder))
      ..createSync(recursive: true);
    final entry = p.join(dir.absolute.path, 'sample_models.dart');
    fixture.copySync(entry);
    return ReflectionGenerator.fromMap({
      'entry_points': [entry],
    }).generate();
  }

  setUp(() {
    if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  });

  tearDown(() {
    if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  });

  test('an entry point outside lib/ is imported relative to the generated '
      'file, and no absolute path is written', () async {
    final code = await generateIn('a');
    expect(code, contains("import 'sample_models.dart' as "));
    final absolute = LineSplitter.split(
      code,
    ).where(_absolutePath.hasMatch).toList();
    expect(absolute, isEmpty, reason: absolute.join('\n'));
    expect(code, isNot(contains(Directory.current.path)));
  });

  test('two checkout locations give the same bytes', () async {
    final first = await generateIn('a');
    final second = await generateIn(p.join('deeper', 'path', 'b'));
    expect(second, first);
    // TOM_REFLECTOR_DIGEST=1 on two hosts: the lines must be equal.
    if (Platform.environment['TOM_REFLECTOR_DIGEST'] == '1') {
      print(
        'DIGEST sample_models.r.dart: ${sha256.convert(utf8.encode(first))}',
      );
    }
  });

  // Without filters the reachability walk reaches SDK-private libraries
  // (dart:_internal) and private types (_ListIterable); the generated file
  // names neither (reflection rfxcompile1), and its relative import resolves.
  test('the generated file analyzes without an error or a warning where it '
      'is written', () async {
    final code = await generateIn(p.join('deeper', 'c'));
    final output = File(
      p.join(scratch.path, 'deeper', 'c', 'sample_models.r.dart'),
    )..writeAsStringSync(code);
    final analyze = await Process.run('dart', ['analyze', output.path]);
    final findings = LineSplitter.split('${analyze.stdout}')
        .where((line) => RegExp(r'^\s*(error|warning) - ').hasMatch(line))
        .toList();
    expect(findings, isEmpty, reason: findings.join('\n'));
    expect(code, isNot(contains("import 'dart:_")));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
