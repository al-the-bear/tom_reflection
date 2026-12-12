/// `reflector` accepts only the options it declares (build_tom unkopt1, found
/// by rfxdocopts1): `reflector --bogus -n` and `reflector --config=x.yaml -n`
/// used to process the project without a word.
///
/// Test IDs: RFX-OPT-1.
library;

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_reflector/src/v2/reflector_tool.dart';

void main() {
  test('RFX-OPT-1: an unknown option and the --config the reflector never '
      'reads are refused; its own options are accepted [2026-12-12]', () {
    List<String> errors(List<String> args) =>
        CliArgParser(toolDefinition: reflectorTool).parse(args).argumentErrors;
    expect(errors(['--bogus', '-n']), [
      contains('`reflector` has no option `--bogus`'),
    ]);
    expect(errors(['--config=nonexistent.yaml', '-n']), [
      contains('`reflector` has no option `--config`'),
    ]);
    expect(errors(['--barel', 'lib/x.dart']), [
      contains('Did you mean `--barrel`?'),
    ]);
    expect(errors(['--barrel', 'lib/x.dart', '-n']), isEmpty);
  });
}
