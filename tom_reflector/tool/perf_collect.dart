/// Runs the performance tests and keeps their `[PERF]` lines as a run file,
/// `testlog/perf_<YYYYMMDD-HHMM>[-<label>].csv` (reflection sce58). Compare
/// two runs with `dart run tool/perf_compare.dart`.
///
/// ```text
/// dart run tool/perf_collect.dart [--label <name>] [--from <log>] [<test path>...]
/// ```
///
/// - `<test path>`: what `dart test` runs (default
///   `test/reflection/performance_test.dart`); its output is shown as usual.
/// - `--from <log>`: read the lines from a saved test log instead of running.
/// - `--label <name>`: appended to the file name (`perf_20261212-0510-cache`).
///
/// Exits with the test run's exit code (2 when it printed no `[PERF]` line,
/// and then writes nothing).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'src/perf_records.dart';

const _defaultTests = ['test/reflection/performance_test.dart'];

Future<void> main(List<String> args) async {
  String? label;
  String? from;
  final tests = <String>[];
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--label':
        label = args[++i];
      case '--from':
        from = args[++i];
      case '-h' || '--help':
        stdout.writeln(
          'usage: dart run tool/perf_collect.dart '
          '[--label <name>] [--from <log>] [<test path>...]',
        );
        return;
      default:
        if (args[i].startsWith('-')) {
          stderr.writeln('unknown option ${args[i]}');
          exit(64);
        }
        tests.add(args[i]);
    }
  }

  final started = DateTime.now();
  final List<String> lines;
  var exitCode = 0;
  if (from != null) {
    lines = File(from).readAsLinesSync();
  } else {
    final run = await _runTests(tests.isEmpty ? _defaultTests : tests);
    lines = run.lines;
    exitCode = run.exitCode;
  }

  final measurements = PerfRun.collect(lines);
  if (measurements.isEmpty) {
    stderr.writeln('No [PERF] line in the output: nothing written.');
    exit(exitCode == 0 ? 2 : exitCode);
  }

  final id = [_stamp(started), ?label].join('-');
  final header = <String, String>{
    'run': id,
    'started': started.toIso8601String().substring(0, 19),
    'host': Platform.localHostname,
    'dart': Platform.version.split(' ').first,
    'commit': await _commit(),
    'tests': from != null
        ? 'from $from'
        : (tests.isEmpty ? _defaultTests : tests).join(' '),
  };
  final file = File(p.join('testlog', 'perf_$id.csv'))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(PerfRun(header, measurements).toCsv());
  stdout.writeln(
    '\n${measurements.length} [PERF] measurements written to ${file.path}',
  );
  exit(exitCode);
}

/// Runs `dart test` on [tests], echoing its output; answers its lines.
Future<({List<String> lines, int exitCode})> _runTests(
  List<String> tests,
) async {
  final process = await Process.start('dart', ['test', ...tests]);
  final lines = <String>[];
  Future<void> pipe(Stream<List<int>> stream, IOSink sink) => stream
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .forEach((line) {
        lines.add(line);
        sink.writeln(line);
      });
  await Future.wait([
    pipe(process.stdout, stdout),
    pipe(process.stderr, stderr),
  ]);
  return (lines: lines, exitCode: await process.exitCode);
}

String _stamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}';
}

/// The checkout's commit, `-dirty` when the package has uncommitted changes.
Future<String> _commit() async {
  final head = await Process.run('git', ['rev-parse', '--short', 'HEAD']);
  if (head.exitCode != 0) return 'unknown';
  final status = await Process.run('git', ['status', '--porcelain', '--', '.']);
  final dirty = '${status.stdout}'.trim().isNotEmpty ? '-dirty' : '';
  return '${'${head.stdout}'.trim()}$dirty';
}
