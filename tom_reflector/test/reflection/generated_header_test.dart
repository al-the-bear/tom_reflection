/// The header of a generated `*.r.dart`: both generators (barrel mode and
/// entry-point mode) keep the analyzer quiet about the generated file.
///
/// A generated file mirrors whatever the reflected packages declare, and
/// analyzer 14 marks much of its own API `@experimental` (reflect_analyzer's
/// regenerated `main.r.dart` raised about 2,000 `experimental_member_use`
/// warnings); deprecated members raise `deprecated_member_use` the same way.
/// Neither can be fixed in the generated file, so the header ignores them.
library;

import 'package:test/test.dart';
import 'package:tom_reflector/src/reflection/generator/reflection_generator.dart'
    as entry_point;
import 'package:tom_reflector/src/reflection/generator/reflection_config.dart';
import 'package:tom_reflector/src/reflection/generator/entry_point_analyzer.dart';
import 'package:tom_reflector/src/reflection/reflection_generator.dart'
    as barrel;
import 'package:tom_reflector/src/reflection/reflection_model.dart';
import 'package:tom_reflector_model/tom_reflector_model.dart';

import '../support/test_builders.dart';

const _ignoreLine =
    '// ignore_for_file: type=lint, deprecated_member_use, '
    'experimental_member_use';

void main() {
  test('barrel mode ignores lints, deprecated and experimental uses', () {
    final root = TestModelBuilders.package(name: 'sample');
    final model = ReflectionModel.fromAnalysis(
      AnalysisResult(
        id: 'empty',
        dartSdkVersion: '3.0.0',
        analyzerVersion: '14.0.0',
        schemaVersion: '1',
        rootPackage: root,
        packages: {'sample': root},
        libraries: {},
        files: {},
      ),
    );

    final code = const barrel.ReflectionGenerator().generate(model);

    expect(code, contains(_ignoreLine));
  });

  test('entry-point mode ignores lints, deprecated and experimental uses',
      () async {
    final generator = entry_point.ReflectionGenerator(
      ReflectionConfig.fromMap({'entry_points': []}),
    );

    final code = await generator.generateFromResult(ReflectionAnalysisResult());

    expect(code, contains(_ignoreLine));
  });
}
