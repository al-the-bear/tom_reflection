/// An annotation's name is what the source writes: `@Entity()` is `Entity`,
/// `@Entity.named()` is `Entity.named`, `@entity` is `entity`.
///
/// The analyzer reports an annotation's element, a constructor for a
/// constructor invocation, and since analyzer 14 the display name of an
/// unnamed constructor is `Entity.new`, which no source ever writes.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflector/tom_reflector.dart';

const _source = '''
class Entity {
  const Entity();
  const Entity.named();
}

const entity = Entity();

@Entity()
class Plain {}

@Entity.named()
class Named {}

@entity
class Constant {}
''';

void main() {
  late Directory root;
  late Map<String, List<String>> annotationsByClass;

  setUpAll(() async {
    root = Directory.systemTemp.createTempSync('annotation_names_');
    File(p.join(root.path, 'pubspec.yaml'))
        .writeAsStringSync('name: annotation_names\n'
            'environment:\n  sdk: ^3.6.0\n');
    final barrel = File(p.join(root.path, 'lib', 'annotation_names.dart'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(_source);

    final result = await TomAnalyzer().analyzeBarrel(
      barrelPath: barrel.path,
      workspaceRoot: root.path,
    );
    annotationsByClass = {
      for (final cls in result.allClasses)
        cls.name: [for (final a in cls.annotations) a.name],
    };
  });

  tearDownAll(() => root.deleteSync(recursive: true));

  test('an unnamed constructor is named by its class', () {
    expect(annotationsByClass['Plain'], ['Entity']);
  });

  test('a named constructor keeps its name', () {
    expect(annotationsByClass['Named'], ['Entity.named']);
  });

  test('a constant is named by itself', () {
    expect(annotationsByClass['Constant'], ['entity']);
  });
}
