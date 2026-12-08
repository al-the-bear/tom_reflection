import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/src/v2/reflection_generator_executor.dart';

/// A target read from a project's `build.yaml` / `buildkit.yaml` names a file
/// of that project, whichever directory the run starts in.
///
/// Found running the generator over a sample with `-s <sample>` from another
/// directory: `lib/reflection_seed.dart` was resolved against the current
/// directory, reported "Target not found", and the run generated nothing and
/// still exited 0.
void main() {
  final project = p.join(p.separator, 'ws', 'samples', 'app');

  test('a plain relative target is anchored to the project', () {
    expect(anchorConfigTargets(project, ['lib/reflection_seed.dart']), [
      p.join(project, 'lib', 'reflection_seed.dart'),
    ]);
  });

  test('globs and absolute paths are left as they are', () {
    final absolute = p.join(p.separator, 'elsewhere', 'main.dart');
    expect(anchorConfigTargets(project, ['lib/**/*.dart', absolute]), [
      'lib/**/*.dart',
      absolute,
    ]);
  });
}
