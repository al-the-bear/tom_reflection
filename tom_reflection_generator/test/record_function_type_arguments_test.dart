/// Record and function types as reflected type arguments (reflection
/// tcextensionb52): a closed one is written into the generated library
/// (`const m.TypeValue<(double, int)>().type`) and reported nowhere; one that
/// names a type parameter cannot be written there, gets no reflected type
/// arguments, and stays a SEVERE `type.reflected_type_args.unsupported_nested`
/// (the user's decision). What the runtime then answers is tested end to end
/// in tom_reflection_test (record_function_type_arguments_test.dart).
/// Test IDs: RGRECFN-1..2.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

void main() {
  final packageRoot = Directory.current.path;

  Future<(ReflectionGenerationResult, String)> generate(String kind) async {
    final fixture = p.join(
      packageRoot,
      'test',
      'fixtures',
      'record_function_${kind}_fixture.dart',
    );
    final result = await generateReflection(
      projectRoot: packageRoot,
      targets: [fixture],
      options: const ReflectionGenerationOptions(noCache: true, force: true),
    );
    final output = File(p.setExtension(fixture, '.reflection.dart'));
    final source = output.readAsStringSync();
    output.deleteSync();
    expect(result.failedCount, 0);
    return (result, source);
  }

  test('RGRECFN-1: closed record and function type arguments are written '
      'out, without a SEVERE diagnostic [2026-12-12]', () async {
    final (result, source) = await generate('closed');
    expect(result.severeCount, 0);
    expect(source, contains('const m.TypeValue<(double, int)>().type'));
    expect(source, contains('const m.TypeValue<void Function()>().type'));
    expect(
      source,
      contains(
        'const m.TypeValue<((int, String), '
        'int Function({required bool flag}))>().type',
      ),
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('RGRECFN-2: open ones, naming a type parameter, stay SEVERE '
      '[2026-12-12]', () async {
    final (result, source) = await generate('open');
    expect(result.severeCount, greaterThan(0));
    expect(source, isNot(contains('TypeValue<(double, T)>')));
    expect(source, isNot(contains('TypeValue<T Function()>')));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
