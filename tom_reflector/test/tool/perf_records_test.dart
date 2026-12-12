/// The `[PERF]` collector and comparison of tool/perf_collect.dart and
/// tool/perf_compare.dart (reflection sce58).
library;

import 'package:test/test.dart';

import '../../tool/src/perf_records.dart';

PerfRun run(
  String host,
  Map<String, int> ms, [
  Map<String, String>? extra,
]) => PerfRun(
  {'run': 'r-$host', 'host': host},
  [for (final e in ms.entries) PerfMeasurement(e.key, e.value, extra ?? {})],
);

void main() {
  group('collecting', () {
    test('reads the [PERF] lines of a test run, with their extras', () {
      final measurements = PerfRun.collect([
        '00:03 +1: analysis time',
        '[PERF] op=analysis.small_fixture ms=2399 types=38 globalMembers=3',
        'not a report',
        '[PERF] op=generate.reused ms=1',
      ]);
      expect(measurements.map((m) => m.op), [
        'analysis.small_fixture',
        'generate.reused',
      ]);
      expect(measurements.first.ms, 2399);
      expect(measurements.first.extra, {'types': '38', 'globalMembers': '3'});
      expect(measurements.last.extra, isEmpty);
    });

    test('a run file reads back as written', () {
      final original = PerfRun(
        {'run': '20261212-0510', 'host': 'mbp', 'commit': 'abc123'},
        const [
          PerfMeasurement('a', 10, {'codeChars': '235850'}),
          PerfMeasurement('b', 0),
        ],
      );
      final text = original.toCsv();
      expect(text, startsWith('# run: 20261212-0510\n'));
      expect(text, contains('op,ms,extra\na,10,codeChars=235850\nb,0,\n'));
      final read = PerfRun.parseCsv(text);
      expect(read.header, original.header);
      expect(read.toCsv(), text);
    });

    test('an op reported more than once counts with its median', () {
      final repeated = PerfRun({}, const [
        PerfMeasurement('a', 300),
        PerfMeasurement('a', 100),
        PerfMeasurement('a', 200),
      ]);
      expect(repeated.byOp()['a']!.ms, 200);
    });
  });

  group('comparing', () {
    test('names the op that moved and by how much', () {
      final changes = comparePerfRuns(
        run('mbp', {'steady': 1000, 'slow': 1000, 'fast': 1000}),
        run('mbp', {'steady': 1100, 'slow': 1600, 'fast': 500}),
      );
      final byOp = {for (final c in changes) c.op: c};
      expect(byOp['steady']!.verdict, PerfVerdict.steady);
      expect(byOp['slow']!.verdict, PerfVerdict.slower);
      expect(byOp['slow']!.ratio, closeTo(1.6, 1e-9));
      expect(byOp['fast']!.verdict, PerfVerdict.faster);
      final text = formatComparison(run('mbp', {}), run('mbp', {}), changes);
      expect(text, contains('Moved: slow 1.60x (SLOWER); fast 0.50x (faster)'));
      expect(text, isNot(contains('WARNING')));
    });

    test('the tolerance decides what moved', () {
      PerfVerdict verdict(double tolerance) => comparePerfRuns(
        run('mbp', {'a': 1000}),
        run('mbp', {'a': 1200}),
        tolerance: tolerance,
      ).single.verdict;
      expect(verdict(0.25), PerfVerdict.steady);
      expect(verdict(0.1), PerfVerdict.slower);
    });

    test('ops under the noise floor in both runs are noise', () {
      final change = comparePerfRuns(
        run('mbp', {'reused': 1}),
        run('mbp', {'reused': 9}),
      ).single;
      expect(change.verdict, PerfVerdict.noise);
    });

    test('an op of one run only is new or gone', () {
      final changes = comparePerfRuns(
        run('mbp', {'old': 100}),
        run('mbp', {'new': 100}),
      );
      expect(
        {for (final c in changes) c.op: c.verdict},
        {'old': PerfVerdict.gone, 'new': PerfVerdict.added},
      );
    });

    test('changed extras are shown with the op', () {
      final change = comparePerfRuns(
        run('mbp', {'generate': 100}, {'codeChars': '234473'}),
        run('mbp', {'generate': 100}, {'codeChars': '235850'}),
      ).single;
      expect(change.changedExtras, {'codeChars': '234473 -> 235850'});
    });

    test('runs of two hosts are compared with a warning', () {
      final before = run('mbp', {'a': 100});
      final after = run('bigbeast', {'a': 100});
      expect(
        formatComparison(before, after, comparePerfRuns(before, after)),
        contains('WARNING: the runs are from different hosts'),
      );
    });
  });
}
