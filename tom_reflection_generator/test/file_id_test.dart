import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

void main() {
  group('FileId', () {
    test('changeExtension rewrites dart suffix', () {
      final id = FileId('example_pkg', 'lib/src/foo.dart');
      final updated = id.changeExtension('.reflection.dart');
      expect(updated.package, equals('example_pkg'));
      expect(updated.path, equals('lib/src/foo.reflection.dart'));
    });

    test('uri resolves to package path', () {
      final id = FileId('example_pkg', 'lib/models/user.dart');
      expect(id.uri.toString(), equals('package:example_pkg/models/user.dart'));
    });

    test('equality uses package and path', () {
      final a = FileId('example_pkg', 'lib/foo.dart');
      final b = FileId('example_pkg', 'lib/foo.dart');
      final c = FileId('example_pkg', 'lib/bar.dart');

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });

  // A seed in a subfolder importing a file in a subfolder of its own folder:
  // the import is relative to the seed and the same on every platform
  // (reflection winrelimport1: on Windows it came out relative to the
  // package root, `example/samples/...` from `example/`).
  group('FileId.forFile and importPathFrom', () {
    const windowsRoot = r'C:\code\tom_core_kernel';
    const posixRoot = '/code/tom_core_kernel';

    FileId windows(String file) => FileId.forFile(
      'tom_core_kernel',
      file,
      packageRoot: windowsRoot,
      context: p.windows,
    );

    FileId posix(String file) => FileId.forFile(
      'tom_core_kernel',
      file,
      packageRoot: posixRoot,
      context: p.posix,
    );

    test('a Windows file path becomes a package-relative path with /', () {
      expect(
        windows(r'C:\code\tom_core_kernel\example\samples\a\01_x.dart').path,
        'example/samples/a/01_x.dart',
      );
    });

    test('the drive letter may differ in case', () {
      expect(
        windows(r'c:\code\tom_core_kernel\test\support\fakes.dart').path,
        'test/support/fakes.dart',
      );
    });

    test('a seed in example/ imports example/samples/... as samples/...', () {
      final seed = windows(
        r'C:\code\tom_core_kernel\example\run_all_samples.reflection.dart',
      );
      final sample = windows(
        r'C:\code\tom_core_kernel\example\samples\shutdown_cleanup'
        r'\02_advanced_shutdown_example.dart',
      );
      expect(
        sample.importPathFrom(seed),
        'samples/shutdown_cleanup/02_advanced_shutdown_example.dart',
      );
    });

    test('Windows and POSIX give the same import', () {
      final fromWindows =
          windows(
            r'C:\code\tom_core_kernel\test\fixtures\twins\twin_a.dart',
          ).importPathFrom(
            windows(
              r'C:\code\tom_core_kernel\test\fixtures\fixture.reflection.dart',
            ),
          );
      final fromPosix =
          posix(
            '/code/tom_core_kernel/test/fixtures/twins/twin_a.dart',
          ).importPathFrom(
            posix(
              '/code/tom_core_kernel/test/fixtures/fixture.reflection.dart',
            ),
          );
      expect(fromWindows, 'twins/twin_a.dart');
      expect(fromWindows, fromPosix);
    });

    test('a file in the seed\'s own folder and one above it', () {
      final seed = posix('/code/tom_core_kernel/example/a/run.reflection.dart');
      expect(
        posix('/code/tom_core_kernel/example/a/run.dart').importPathFrom(seed),
        'run.dart',
      );
      expect(
        posix('/code/tom_core_kernel/example/b.dart').importPathFrom(seed),
        '../b.dart',
      );
    });
  });
}
