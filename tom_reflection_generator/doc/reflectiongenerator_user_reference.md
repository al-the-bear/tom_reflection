# Reflection Generator User Reference

Quick reference for Tom reflection code generation.

---

## 1. Overview

The Reflection Generator creates `.reflection.dart` files for Dart files using `@reflection` annotations from `tom_reflection`. Provides runtime reflection without mirrors.

**Key Features:**

- The `reflectiongenerator` command line, standalone or as `buildkit :reflectiongenerator`
- Glob pattern support for batch processing
- Configurable in the package's `buildkit.yaml`
- Works with annotations on classes, methods, and properties

---

## 2. Command Line Usage

```bash
reflectiongenerator [options] [targets...]
```

In a Tom workspace `reflectiongenerator` is the shared binary of the binaries
layer `tom_binaries` (`$TOM_BINARY_PATH/<platform>/reflectiongenerator`), and
the generator is run through buildkit:

```bash
# In the package
buildkit :reflectiongenerator

# Over a tree of packages
buildkit -s <path> -r :reflectiongenerator
```

The workspace pipelines `build`, `buildupdate` and `setup` run
`:reflectiongenerator`. Outside a Tom workspace, add `tom_reflection_generator`
as a dev dependency and run `dart run tom_reflection_generator`, which takes the
same arguments.

### Options

| Option | Short | Description |
| -------- | ------- | ------------- |
| `--all` | — | Process directories recursively |
| `--package` | — | Reflection package name (default: `tom_reflection`) |
| `--extension` | `-e` | Output file extension (default: `.reflection.dart`) |
| `--config` | `-c` | `build.yaml` path for the fallback configuration (default: `build.yaml`) |
| `--useAllCapabilities` | — | Use all capabilities (full reflection) |
| `--check` | — | Verify committed output instead of writing it; fail on drift, naming the stale file |
| `--force` | `-f` | Rewrite every output, also an unchanged one, and stamp this generator's version (§ 8.6) |
| `--timings` | — | After the run, print where its time went (per phase, per origin, lookups); output unchanged |
| `--segment-only` | — | Process only the package's reflection segment, not its configured targets; with `--check`, the check before publishing (§ 8.5) |
| `--no-link` | — | Generate the whole program into a seed instead of linking it against segments (§ 8.4) |
| `--verbose` | `-v` | Enable verbose output |
| `--help` | `-h` | Show usage help |

`reflectiongenerator --help` also lists the cache and project-traversal options.

---

## 3. Targets

Without targets the generator processes the package's configured targets
(§ 6). Targets on the command line replace them: files, directories, or glob
patterns.

```bash
# Configured targets
reflectiongenerator

# Single file
reflectiongenerator lib/main.dart

# Directory (requires --all)
reflectiongenerator --all lib/

# Glob patterns (quote to prevent shell expansion)
reflectiongenerator "lib/**/*.dart"

# Multiple patterns
reflectiongenerator "lib/**/*.dart" "test/**_test.dart"
```

There are no subcommands: every argument that is not an option is a target. A
target that is neither a glob nor an existing file or directory fails the run
with `Target not found: <target>` and exit code 1, before anything is analyzed
or written. A word such as `build` is such a target: generating from the
configuration is the command without targets.

### Glob Pattern Examples

| Pattern | Matches |
| --------- | --------- |
| `*.dart` | Dart files in current directory |
| `**/*.dart` | All Dart files recursively |
| `lib/**/*.dart` | All Dart files under lib/ |
| `lib/src/*_model.dart` | Files ending in `_model.dart` in lib/src |
| `{lib,test}/**/*.dart` | All Dart files in lib/ or test/ |

---

## 4. Verifying the Output

```bash
# Compare the committed output with what the generator emits; writes nothing
buildkit :reflectiongenerator --check

# The package's segment only: the check before publishing (§ 8.5)
reflectiongenerator --check --segment-only
```

`--check` regenerates in memory and fails naming every stale or missing file.
The remedy is a normal run, followed by committing the result.

---

## 5. The build_runner Builder

The package also ships a `build_runner` builder, `reflection_generator`
(`lib/reflection_generator.dart`), for projects that use build_runner. It is
not recommended: it lacks what the command-line generator has. It generates
each input as a whole program (no reflection segments and no linking against
them), has no `--check`, rewrites its outputs on every build, ignores
`buildkit.yaml` and always writes `.reflection.dart`.

```yaml
targets:
  $default:
    builders:
      tom_reflection_generator:reflection_generator:
        generate_for:
          - lib/**/*.dart
        options:
          extension: .reflection.dart   # read by the CLI fallback; the builder ignores it
```

```bash
dart run build_runner build
```

---

## 6. Configuration Reference

### 6.1 buildkit.yaml Options

The `tom_reflection_generator:` section of the package's `buildkit.yaml`:

```yaml
tom_reflection_generator:
  generate_for:
    - lib/main.dart
  reflection_segment: true
```

| Option | Type | Default | Description |
| -------- | ------ | --------- | ------------- |
| `generate_for` | List\<String\> | — | Entry points or glob patterns for input files |
| `reflection_segment` | bool | `false` | Also write the package's reflection segment (`lib/src/<package>.reflection_segment.dart`) and its manifest (§ 8.3) |
| `package` | String | `tom_reflection` | Reflection package whose annotations trigger generation |
| `extension` | String | `.reflection.dart` | Output file extension |
| `use_all_capabilities` | bool | `false` | Generate full reflection metadata |

A package with neither `generate_for` nor `reflection_segment: true` is skipped.

### 6.2 build.yaml Fallback

When `buildkit.yaml` has no `tom_reflection_generator:` section (a package not
set up with buildkit), the generator reads the builder's entry in `build.yaml`:
its `generate_for`, and the `reflection_segment` and `extension` options.

```yaml
targets:
  $default:
    builders:
      tom_reflection_generator:reflection_generator:
        generate_for:
          - lib/main.dart
        options:
          reflection_segment: true
          extension: .reflection.dart
```

### 6.3 Command-Line Options

| Option | Default | Description |
| -------- | --------- | ------------- |
| `--package` | `tom_reflection` | Reflection package name |
| `--extension` | `.reflection.dart` | Output file extension |
| `--useAllCapabilities` | `false` | Generate full reflection metadata |
| `--check` | `false` | Compare against committed output instead of writing it |
| `--force` | `false` | Rewrite every output and stamp this generator's version |
| `--timings` | `false` | Print a timing breakdown of the run; output unchanged |
| `--segment-only` | `false` | Process only the package's reflection segment (§ 8.5) |
| `--no-link` | `false` | Generate the whole program into a seed instead of linking it against segments (§ 8.4) |

---

## 7. Annotations

### 7.1 Basic Usage

```dart
import 'package:tom_reflection/tom_reflection.dart';

@TomComponent()
class MyClass {
  String name;
  int count;
  
  MyClass(this.name, this.count);
  
  void doSomething() { }
}
```

### 7.2 Common Annotations

| Annotation | Description |
| ------------ | ------------- |
| `@TomComponent()` | Mark class for reflection |
| `@TomReflectable()` | Make class reflectable |
| `@TomIgnore()` | Exclude from reflection |

---

## 8. Generated Output

### 8.1 Output Location

Generated files are placed next to source files:

```text
lib/
  models/
    user.dart           # Source
    user.reflection.dart  # Generated
```

### 8.2 Output Content

A generated `.reflection.dart` is a library of its own, not a part: it imports
the libraries whose classes it mirrors, defines the reflection data as one map
from each reflector to its `ReflectorData`, and an `initializeReflection()`
that installs it:

```dart
// GENERATED CODE - DO NOT MODIFY BY HAND
import 'user.dart' as prefix0;
import 'package:tom_reflection/generated.dart' as r;

final _data = <r.Reflection, r.ReflectorData>{
  const prefix0.MyReflector(): r.ReflectorData(/* mirrors, types, ... */),
};

void initializeReflection() {
  r.data = _data;
  r.memberSymbolMap = _memberSymbolMap;
}
```

The entry point calls `initializeReflection()` first in `main`.

### 8.3 Reflection Segments

With `reflection_segment: true` a run in a package also writes its
**reflection segment** and its **manifest**:

- `lib/src/<package>.reflection_segment.dart` — the reflection data of the
  classes declared in the package (`reflectionSegment`,
  `reflectionSegmentMemberSymbols`, `reflectionSegmentName`); classes of other
  packages are referred to by `Type`, and a class's members inherited from
  another package's class are composed by the runtime. It never initializes
  reflection: a program registers it with `registerReflectionData`
  (tom_reflection 1.1.0).
- `lib/src/<package>.reflection_segment.manifest.yaml` — its fingerprint:
  format version, generator and runtime versions, a hash of the package's
  sources, the foreign declarations it depends on, and per reflector its
  identity, capabilities, classes and the foreign `Type`s it refers to.

A reflector with `subtypeQuantifyCapability` or a global quantifier gets no
segment. `--check` reports a stale or missing segment like a stale seed.

A segment imports every library its mirrors name, also an annotation's library
a dependency only re-exports. When it imports a package the pubspec does not
declare under `dependencies:` (`dart pub publish` refuses that under `lib/`),
the run warns, naming the package and the libraries, and goes on:
`WARNING: the reflection segment of <package> imports package:meta/meta.dart,
but meta is not among the dependencies of <package>: add meta to its pubspec's
dependencies ...`. The run's result carries them
(`segmentUndeclaredImports`). The full description:
`doc/reflection_generator.md` § Reflection Segments.

### 8.4 Linked seeds

A program's seed is linked against the segments of the packages it reaches:
it holds only the classes no segment holds (the program's own, classes of
packages without a segment, SDK and third-party classes), and its
`initializeReflection()` registers its own data and then every linked
segment (the program's classes first in `annotatedClasses`, as in a whole
program). Stale segments of path packages are regenerated first; stale segments
from the pub cache are left out with a warning, their classes generated into
the seed. Without any usable segment the seed is the same as without linking;
`--no-link` turns linking off. Details: `doc/reflection_generator.md`
§ Linking a program.

### 8.5 Publishing a package with a segment

A published segment is used from the pub cache, where nothing regenerates it:
a program linked against a stale one leaves it out (§ 8.4). So a package's
segment must be current when the package is published:

```bash
reflectiongenerator --check --segment-only
```

checks only the segment and its manifest — not the package's configured
targets — and fails when either is stale or missing; without `--check`,
`--segment-only` regenerates them. A package without `reflection_segment: true`
fails `--segment-only` with "has no reflection segment" rather than passing.
In the Tom workspace the staged publishing script
(`_bin/publishing/publish_staged.sh`) runs this check, requires both files
committed, and refuses a segment that imports an undeclared package (§ 8.3),
before it stages a package.

### 8.6 Unchanged Output

A run writes only what changed: an output whose bytes are what the generator
emits is not rewritten, and a segment made by another generator version whose
code is the same is kept as it is, its old version stamp included. `--force`
rewrites every output and stamps the current generator version. Details:
`doc/reflection_generator.md` § Unchanged output.

---

## 9. Programmatic API

### 9.1 Basic Usage

```dart
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

Future<void> main() async {
  final resolver = await StandaloneLibraryResolver.create('/path/to/project');
  
  try {
    final generator = GeneratorImplementation();
    final inputId = FileId('my_package', 'lib/main.dart');
    final outputId = inputId.changeExtension('.reflection.dart');
    final library = await resolver.libraryFor(inputId);
    final visibleLibraries = await resolver.libraries;

    final source = await generator.buildMirrorLibrary(
      resolver,
      inputId,
      outputId,
      library,
      visibleLibraries.cast(),
      true,
      const [],
    );

    print('Generated ${source.length} bytes');
  } finally {
    resolver.dispose();
  }
}
```

A `FileId`'s path is relative to the package root and uses `/` on every
platform. To make one from a file path, use
`FileId.forFile('my_package', filePath, packageRoot: '/path/to/project')`: a
Windows path with `\` would otherwise make the generated imports relative to
the package root instead of to the generated file.

### 9.2 Running the CLI from Code

A tool that drives the generator the way the command line does calls
`runReflectionGenerator` with the same arguments and answers whether it
succeeded:

```dart
import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart'
    show runWithConsoleMarkdown;
import 'package:tom_reflection_generator/reflection_generator_v2.dart';

Future<void> main() => runWithConsoleMarkdown(() async {
  // No targets: generate what the project's configuration names.
  if (!await runReflectionGenerator(const [])) exitCode = 1;
});
```

buildkit runs the generator as a nested tool; see the buildkit user guide.

---

## 10. Troubleshooting

### Common Issues

| Issue | Solution |
| ----- | -------- |
| No output generated | Ensure class has `@TomComponent()` annotation |
| Analyzer errors | Fix compilation errors in source first |
| Missing pubspec.yaml | Run from project root directory |

### Debug Mode

```bash
reflectiongenerator --all lib/ --verbose
```

### Clean Build

```bash
# Delete generated files
find lib -name "*.reflection.dart" -delete

# Regenerate
reflectiongenerator --all lib/
```

---

## 11. Best Practices

1. **Call `initializeReflection()`** - The entry point imports its generated library and calls it first in `main` (§ 8.2)
2. **Version control** - Commit generated files for reproducibility
3. **Check before committing** - `buildkit :reflectiongenerator --check` catches stale output
4. **Quote globs** - Prevent shell expansion: `"lib/**/*.dart"`
5. **Fix errors first** - Generator requires valid Dart source
