/// What an analysis result records as the Dart SDK and analyzer it ran with,
/// and what a committed snapshot records instead (reflection rgver1).
// The analysis takes the SDK's libraries too: longer than the default timeout
// while the whole suite runs at once.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflector/tom_reflector.dart';
import 'package:yaml/yaml.dart';

void main() {
  final fixture = p.join(
    'test',
    'reflection',
    'fixtures',
    'sample_models.dart',
  );
  // One analysis for every test.
  late AnalysisResult result;
  setUpAll(() async {
    result = await TomAnalyzer().analyzeBarrel(barrelPath: fixture);
  });

  test(
    'an analysis records the SDK it ran on and the analyzer it ran with',
    () {
      expect(result.dartSdkVersion, Platform.version.split(' ').first);
      expect(result.analyzerVersion, analyzerPackageVersion);
    },
  );

  test('analyzerPackageVersion is the analyzer tom_reflector resolves', () {
    // An analyzer upgrade moves the lock; this keeps the constant with it.
    final lock = loadYaml(File('pubspec.lock').readAsStringSync()) as YamlMap;
    final analyzer = (lock['packages'] as YamlMap)['analyzer'] as YamlMap;
    expect(analyzerPackageVersion, analyzer['version']);
  });

  test(
    'without tool versions both are written as unrecorded and read back',
    () {
      final yaml = YamlSerializer.encode(result, toolVersions: false);
      expect(yaml, contains('dartSdkVersion: $unrecordedToolVersion'));
      expect(yaml, contains('analyzerVersion: $unrecordedToolVersion'));
      final read = YamlDeserializer.decode(yaml);
      expect(read.dartSdkVersion, unrecordedToolVersion);
      expect(read.analyzerVersion, unrecordedToolVersion);
      final json = JsonSerializer.toMap(result);
      expect(json['dartSdkVersion'], result.dartSdkVersion);
    },
  );

  test('every committed analysis snapshot records no tool version', () {
    final snapshots = Directory(p.join('test', 'build_examples'))
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.analysis.yaml'))
        .toList();
    expect(snapshots, isNotEmpty);
    final recorded = <String>[
      for (final file in snapshots)
        for (final line in file.readAsLinesSync().take(5))
          if (RegExp(r'^(dartSdkVersion|analyzerVersion): ').hasMatch(line) &&
              !line.endsWith(': $unrecordedToolVersion'))
            '${file.path}: $line',
    ];
    expect(
      recorded,
      isEmpty,
      reason:
          'regenerate the snapshot with --snapshot (test/build_examples/'
          'README.md): ${recorded.join('\n')}',
    );
  });
}
