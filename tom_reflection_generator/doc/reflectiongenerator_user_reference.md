# Reflection Generator User Reference

Quick reference for Tom reflection code generation.

---

## 1. Overview

The Reflection Generator creates `.reflection.dart` files for Dart files using `@reflection` annotations from `tom_reflection`. Provides runtime reflection without mirrors.

**Key Features:**

- Standalone CLI and build_runner integration
- Glob pattern support for batch processing
- Configurable via build.yaml
- Works with annotations on classes, methods, and properties

---

## 2. Command Line Usage

```bash
dart run tom_reflection_generator [command] [options] <targets...>
```

### Commands

| Command | Description |
| --------- | ------------- |
| `generate` | Process specific files/patterns (default) |
| `build` | Use build.yaml configuration |

### Options

| Option | Short | Description |
| -------- | ------- | ------------- |
| `--all` | — | Process directories recursively |
| `--package` | `-p` | Reflection package name (default: `tom_reflection`) |
| `--extension` | `-e` | Output file extension (default: `.reflection.dart`) |
| `--config` | `-c` | Config file path for build mode (default: `build.yaml`) |
| `--useAllCapabilities` | — | Use all capabilities (full reflection) |
| `--check` | — | Verify committed output instead of writing it; fail on drift |
| `--timings` | — | After the run, print where its time went (per phase, per origin, lookups); output unchanged |
| `--segment-only` | — | Process only the package's reflection segment, not its configured targets; with `--check`, the check before publishing (§ 8.5) |
| `--no-link` | — | Generate the whole program into a seed instead of linking it against segments (§ 8.4) |
| `--verbose` | `-v` | Enable verbose output |
| `--help` | `-h` | Show usage help |

---

## 3. Generate Mode (Default)

Process specific files, directories, or glob patterns.

```bash
# Single file
dart run tom_reflection_generator lib/main.dart

# With explicit command
dart run tom_reflection_generator generate lib/models/user.dart

# Directory (requires --all)
dart run tom_reflection_generator --all lib/

# Glob patterns (quote to prevent shell expansion)
dart run tom_reflection_generator "lib/**/*.dart"

# Multiple patterns
dart run tom_reflection_generator "lib/**/*.dart" "test/**_test.dart"
```

### Glob Pattern Examples

| Pattern | Matches |
| --------- | --------- |
| `*.dart` | Dart files in current directory |
| `**/*.dart` | All Dart files recursively |
| `lib/**/*.dart` | All Dart files under lib/ |
| `lib/src/*_model.dart` | Files ending in `_model.dart` in lib/src |
| `{lib,test}/**/*.dart` | All Dart files in lib/ or test/ |

---

## 4. Build Mode

Use build.yaml configuration for consistent builds.

```bash
# Use default build.yaml
dart run tom_reflection_generator build

# Custom config file
dart run tom_reflection_generator build --config reflection.yaml

# Override with glob patterns
dart run tom_reflection_generator build "test/**_test.dart"

# Verbose build
dart run tom_reflection_generator build -v
```

---

## 5. build_runner Integration

### 5.1 Setup

Add to `pubspec.yaml`:

```yaml
dependencies:
  tom_reflection: ^1.0.0

dev_dependencies:
  build_runner: ^2.4.0
  tom_reflection_generator: ^1.0.0
```

### 5.2 Configuration (build.yaml)

Configure in your project's `build.yaml`:

```yaml
targets:
  $default:
    builders:
      tom_reflection_generator|reflection_generator:
        generate_for:
          - lib/**/*.dart
          - test/**_test.dart
        options:
          formatted: true
          extension: .reflection.dart
```

### 5.3 Running build_runner

```bash
# One-time build
dart run build_runner build

# Watch mode (rebuilds on changes)
dart run build_runner watch

# Clean and rebuild
dart run build_runner build --delete-conflicting-outputs
```

---

## 6. Configuration Reference

### 6.1 build.yaml Options

| Option | Type | Default | Description |
| -------- | ------ | --------- | ------------- |
| `generate_for` | List\<String\> | **required** | Glob patterns for input files |
| `formatted` | bool | `true` | Format generated code |
| `extension` | String | `.reflection.dart` | Output file extension |
| `reflection_segment` | bool | `false` | Also write the package's reflection segment (`lib/src/<package>.reflection_segment.dart`) and its manifest (§ 8.3) |

### 6.2 Standalone CLI Options

| Option | Default | Description |
| -------- | --------- | ------------- |
| `--package` | `tom_reflection` | Reflection package name |
| `--extension` | `.reflection.dart` | Output file extension |
| `--useAllCapabilities` | `false` | Generate full reflection metadata |
| `--check` | `false` | Compare against committed output instead of writing it |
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
segment. `--check` reports a stale or missing segment like a stale seed. The
full description: `doc/reflection_generator.md` § Reflection Segments.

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
dart run tom_reflection_generator --check --segment-only
```

checks only the segment and its manifest — not the package's configured
targets — and fails when either is stale or missing; without `--check`,
`--segment-only` regenerates them. A package without `reflection_segment: true`
fails `--segment-only` with "has no reflection segment" rather than passing.
In the Tom workspace the staged publishing script
(`_bin/publishing/publish_staged.sh`) runs this check, and requires both files
committed, before it stages a package.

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

### 9.2 Running the CLI from Code

A tool that drives the generator the way the command line does calls the CLI
entry point with the same arguments:

```dart
import 'package:tom_reflection_generator/cli.dart';

Future<void> main() async {
  await runReflectionGeneratorCli(['build']);
}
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
| Part directive missing | Add `part 'file.reflection.dart';` to source |

### Debug Mode

```bash
dart run tom_reflection_generator --all lib/ --verbose
```

### Clean Build

```bash
# Delete generated files
find lib -name "*.reflection.dart" -delete

# Regenerate
dart run tom_reflection_generator --all lib/
```

---

## 11. Best Practices

1. **Add part directives** - Source files need `part 'file.reflection.dart';`
2. **Version control** - Commit generated files for reproducibility
3. **Use build_runner** - For automatic regeneration on file changes
4. **Quote globs** - Prevent shell expansion: `"lib/**/*.dart"`
5. **Fix errors first** - Generator requires valid Dart source
