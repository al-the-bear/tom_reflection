/// Compares two `[PERF]` run files written by `tool/perf_collect.dart` and
/// names the ops that moved, with their ratio (reflection sce58).
///
/// ```text
/// dart run tool/perf_compare.dart [<before.csv> <after.csv>]
///     [--tolerance 0.25] [--noise-floor 50] [--fail-on-regression]
/// ```
///
/// - Without files: the two newest `testlog/perf_*.csv`.
/// - `--tolerance`: an op moved when after / before leaves `1 ± tolerance`
///   (default 0.25: slower above 1.25x, faster below 0.80x).
/// - `--noise-floor`: ops under this many ms in both runs are noise
///   (default 50).
/// - `--fail-on-regression`: exit 1 when an op got slower.
///
/// Compare runs of one machine: the same test measures 40-70 % apart between
/// an isolated run and a full-suite run on one host, and further apart
/// between hosts. A different host is reported as a warning.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'src/perf_records.dart';

void main(List<String> args) {
  var tolerance = 0.25;
  var noiseFloor = 50;
  var failOnRegression = false;
  final files = <String>[];
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--tolerance':
        tolerance = double.parse(args[++i]);
      case '--noise-floor':
        noiseFloor = int.parse(args[++i]);
      case '--fail-on-regression':
        failOnRegression = true;
      case '-h' || '--help':
        stdout.writeln(
          'usage: dart run tool/perf_compare.dart [<before.csv> <after.csv>] '
          '[--tolerance 0.25] [--noise-floor 50] [--fail-on-regression]',
        );
        return;
      default:
        if (args[i].startsWith('-')) {
          stderr.writeln('unknown option ${args[i]}');
          exit(64);
        }
        files.add(args[i]);
    }
  }

  if (files.isEmpty) files.addAll(_newestTwo());
  if (files.length != 2) {
    stderr.writeln(
      'Give two run files, or none to compare the two newest '
      'testlog/perf_*.csv (found ${files.length}).',
    );
    exit(64);
  }

  final before = PerfRun.parseCsv(File(files[0]).readAsStringSync());
  final after = PerfRun.parseCsv(File(files[1]).readAsStringSync());
  final changes = comparePerfRuns(
    before,
    after,
    tolerance: tolerance,
    noiseFloorMs: noiseFloor,
  );
  stdout.write(formatComparison(before, after, changes));
  if (failOnRegression && changes.any((c) => c.verdict == PerfVerdict.slower)) {
    exit(1);
  }
}

/// The two newest run files, older first: by the time in their names, then
/// (two runs of one minute) by when they were written.
List<String> _newestTwo() {
  final dir = Directory('testlog');
  if (!dir.existsSync()) return const [];
  final stamp = RegExp(r'^perf_(\d{8}-\d{4})');
  final runs =
      [
        for (final file in dir.listSync().whereType<File>())
          if (stamp.firstMatch(p.basename(file.path)) case final match?)
            (
              path: file.path,
              stamp: match[1]!,
              written: file.lastModifiedSync(),
            ),
      ]..sort((a, b) {
        final byStamp = a.stamp.compareTo(b.stamp);
        return byStamp != 0 ? byStamp : a.written.compareTo(b.written);
      });
  final paths = [for (final run in runs) run.path];
  return paths.length < 2 ? paths : paths.sublist(paths.length - 2);
}
