/// The generator lays out its own output (`layoutGeneratedCode`), without a
/// formatter: a bracket group that does not fit on its line is broken, its
/// elements indented by two spaces; only whitespace between tokens changes,
/// never a string literal or a comment.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:test/test.dart';
import 'package:tom_reflection_generator/src/reflection_generator/code_layout.dart';

/// [code] without whitespace outside string literals: what a layout may not
/// change. The inputs here keep their strings free of whitespace.
String _tokens(String code) => code.replaceAll(RegExp(r'\s'), '');

void _expectValidLayout(String input, String output) {
  expect(_tokens(output), _tokens(input), reason: 'only whitespace may change');
  expect(
    layoutGeneratedCode(output),
    output,
    reason: 'a laid-out text is laid out already',
  );
}

void main() {
  group('layoutGeneratedCode', () {
    test('a line that fits stays as it is', () {
      const code = 'final a = <int>[1, 2, 3];\n';
      expect(layoutGeneratedCode(code), code);
    });

    test('a long call puts each argument on its own line', () {
      final args = List.generate(6, (i) => 'r.Mirror($i, const <int>[$i])');
      final code = 'final m = r.Data(${args.join(', ')});\n';
      final out = layoutGeneratedCode(code);
      expect(out, '''
final m = r.Data(
  r.Mirror(0, const <int>[0]),
  r.Mirror(1, const <int>[1]),
  r.Mirror(2, const <int>[2]),
  r.Mirror(3, const <int>[3]),
  r.Mirror(4, const <int>[4]),
  r.Mirror(5, const <int>[5])
);
''');
      _expectValidLayout(code, out);
    });

    test('a long list of atoms is filled up to the width', () {
      final code =
          'const x = <int>[${List.generate(60, (i) => i).join(', ')}];\n';
      final out = layoutGeneratedCode(code);
      final lines = out.split('\n').where((l) => l.isNotEmpty).toList();
      expect(lines.first, 'const x = <int>[');
      expect(lines.last, '];');
      expect(lines.length, greaterThan(3));
      expect(lines.length, lessThan(10), reason: 'filled, not one per line');
      for (final line in lines) {
        expect(line.length, lessThanOrEqualTo(layoutWidth), reason: line);
      }
      _expectValidLayout(code, out);
    });

    test('a long map puts each entry on its own line', () {
      final entries = List.generate(12, (i) => "r'member$i': $i");
      final code = 'final s = {${entries.join(', ')}};\n';
      final out = layoutGeneratedCode(code);
      expect(out, contains("{\n  r'member0': 0,\n  r'member1': 1,\n"));
      expect(out, endsWith("  r'member11': 11\n};\n"));
      _expectValidLayout(code, out);
    });

    test('nested groups indent by two spaces per level; a sole list or map '
        'argument hugs its parentheses', () {
      final inner = List.generate(
        5,
        (i) => "r'n$i': (dynamic i) => i.n$i",
      ).join(', ');
      final code = 'final d = r.Data(<m.TypeMirror>[r.Mirror({$inner})]);\n';
      final out = layoutGeneratedCode(code);
      expect(out, '''
final d = r.Data(<m.TypeMirror>[
  r.Mirror({
    r'n0': (dynamic i) => i.n0,
    r'n1': (dynamic i) => i.n1,
    r'n2': (dynamic i) => i.n2,
    r'n3': (dynamic i) => i.n3,
    r'n4': (dynamic i) => i.n4
  })
]);
''');
      for (final line in out.split('\n')) {
        expect(line.length, lessThanOrEqualTo(layoutWidth), reason: line);
      }
      _expectValidLayout(code, out);
    });

    test('string literals are never broken, whatever they hold', () {
      final strings = [
        "r'[]='",
        "'a,b(c)[d]{e}'",
        '"x,y(z)"',
        r"'${f(a,b)}'",
        r"'$v,(w)'",
        "'''p,(q)'''",
        r"r'''s,[t]'''",
        r"'esc\',(u)'",
      ];
      final code =
          'final s = r.Data(${List.filled(3, strings.join(', ')).join(', ')});\n';
      final out = layoutGeneratedCode(code);
      for (final s in strings) {
        expect(out, contains(s));
      }
      _expectValidLayout(code, out);
    });

    test('a line comment ends the line it is on', () {
      final args = List.generate(8, (i) => 'r.Mirror($i)').join(', ');
      final code = 'final m = r.Data($args); // keep, (this) [as] {is}\n';
      final out = layoutGeneratedCode(code);
      expect(out, contains('); // keep, (this) [as] {is}\n'));
      _expectValidLayout(code, out);
    });

    test('type arguments stay together; a less-than is no bracket', () {
      final members = List.generate(
        6,
        (i) => "r'<$i': (dynamic instance) => (x) => instance < x",
      ).join(', ');
      final code =
          'final d = <r.Reflection, r.ReflectorData>{const p.R(): r.D({$members})};\n';
      final out = layoutGeneratedCode(code);
      expect(out, startsWith('final d = <r.Reflection, r.ReflectorData>{\n'));
      expect(
        out,
        contains("r'<0': (dynamic instance) => (x) => instance < x,"),
      );
      _expectValidLayout(code, out);
    });

    test('a short group of atoms is never broken, even past the width', () {
      final entries = List.generate(
        3,
        (i) =>
            "r'c$i': (bool b) => (low, high) => b ? prefix0.LongerNumberRange<num>(low, high) : null",
      ).join(', ');
      final code = 'final c = {$entries};\n';
      final out = layoutGeneratedCode(code);
      expect(
        out,
        contains("prefix0.LongerNumberRange<num>(low, high) : null,\n"),
      );
      _expectValidLayout(code, out);
    });

    test('a group that already spans lines is left as it is', () {
      final code = '''
void initializeReflection() {
  r.data = _data;
  r.memberSymbolMap = _memberSymbolMap;
}
''';
      expect(layoutGeneratedCode(code), code);
    });

    test('the output of a realistic mirror parses without errors', () {
      final members = List.generate(
        20,
        (i) =>
            "r.MethodMirrorImpl(r'm$i', 1048578, $i, -1, 2, 2, null, "
            'const <int>[$i, ${i + 1}], const <int>[], const <Object>[], '
            "const <int>[], const prefix0.MyReflection(), const [])",
      ).join(', ');
      final code =
          '''
import 'package:tom_reflection/mirrors.dart' as m;
import 'package:tom_reflection/generated.dart' as r;

final _data = <r.Reflection, r.ReflectorData>{const prefix0.MyReflection(): r.ReflectorData(<m.TypeMirror>[r.NonGenericClassMirrorImpl(r'A', r'x.A', 134217735, 0, const prefix0.MyReflection(), const <int>[-1], null, null, -1, {r'n': () => prefix0.A.n}, {}, {r'': (bool b) => () => b ? prefix0.A() : null}, -1, -1, const <int>[-1], null, {r'==': 1, r'toString': 0})], <m.DeclarationMirror>[$members], null, <Type>[prefix0.A], 1, {r'==': (dynamic instance) => (x) => instance == x, r'[]=': (dynamic instance) => (x, v) => instance[x] = v}, {}, null, [const [0, 0, null], const [2, 0, const [#z]]])};
''';
      final out = layoutGeneratedCode(code);
      final parsed = parseString(content: out, throwIfDiagnostics: false);
      expect(parsed.errors, isEmpty);
      for (final line in out.split('\n')) {
        expect(line.length, lessThanOrEqualTo(layoutWidth), reason: line);
      }
      _expectValidLayout(code, out);
    });
  });
}
