# tom_reflection_generator

> Part of the Tom Framework reflection toolkit. **Derived from the
> [`reflectable`](https://pub.dev/packages/reflectable) package by the Dart team**
> ([`google/reflectable.dart`](https://github.com/google/reflectable.dart),
> "Copyright (c) 2015, Dart", BSD-3-Clause); Tom-specific refactoring, fixes and
> enhancements © 2024–2026 Peter Nicolai Alexis Kyaw, released under the same
> BSD-3-Clause terms. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).

The code generator for **engine 1** of the Tom reflection toolkit. It reads the
`@reflector` annotations produced with [`tom_reflection`](../tom_reflection/README.md)
and emits the `*.reflection.dart` files that hold the precomputed,
capability-gated mirror data.

Reflection code is generated with the **`reflectiongenerator` command-line
generator** (built on `tom_build_base` v2), which also nests under buildkit as
`buildkit :reflectiongenerator`. The package also ships a `build_runner`
builder for projects that use build_runner; it is not recommended (see
[The build_runner builder](#the-build_runner-builder)).

## Overview

`tom_reflection` keeps generated code small by gating it behind *capabilities*.
This package is the tool that does the gating: it runs the Dart **analyzer** over
your sources, finds classes annotated with a `Reflection` subclass, reads the
capabilities that reflector declares, and writes exactly the mirror data those
capabilities require into a sibling `*.reflection.dart` file. Your app then calls
the generated `initializeReflection()` once and reflects at runtime.

```text
   your sources                 tom_reflection_generator              output
@myReflector class Foo  ──►  analyze → read capabilities → emit  ──►  foo.reflection.dart
                             (reflectiongenerator)
```

A package can also carry its own **reflection segment** (`reflection_segment:
true`): the mirror data of the classes it declares, in
`lib/src/<package>.reflection_segment.dart` with a manifest holding its
fingerprint, generated once and committed (and published) with the package. A
program's `*.reflection.dart` is then **linked** against the segments of the
packages it reaches: it holds only the classes no segment holds, and its
`initializeReflection()` registers its own data and then each segment
(`tom_reflection` 1.1.0 and later). A change in a package moves that package's
segment, not every program's file. Without any segment the output is the
whole program, as before.

The generator runs on its own analyzer infrastructure
(`StandaloneLibraryResolver`, `FileId`) and the generation core
(`GeneratorImplementation`). It is built on the
[`tom_build_base`](../../basics/tom_build_base/README.md) v2 tool framework, which
gives it standard arg parsing, `--help`/`--version`, project traversal and
buildkit nesting.

## Installation

Your shipped package depends only on `tom_reflection`; the generator is a
development-time tool.

In a Tom workspace the generator is the shared binary of the binaries layer
`tom_binaries` (`$TOM_BINARY_PATH/<platform>/reflectiongenerator`), run through
buildkit; a package needs no dependency on this package to use it.

Outside a Tom workspace, add the package as a dev dependency and run it with
`dart run tom_reflection_generator`, which takes the same arguments as the
binary:

```yaml
dev_dependencies:
  tom_reflection_generator: ^1.15.0
```

Or:

```bash
dart pub add --dev tom_reflection_generator
```

**SDK:** Dart `^3.10.4`. Pulls in `analyzer ^14`, `build` 4–5, `crypto`,
[`tom_analyzer_shared`](https://pub.dev/packages/tom_analyzer_shared) (summary
cache), `tom_build_base` (v2 tool framework) and `tom_reflection`.

## Features

| Surface | Entry point | Use it for |
| ------- | ----------- | ---------- |
| Buildkit-nested CLI | `buildkit :reflectiongenerator` | Generation in a Tom workspace, per package or over a tree. |
| Standalone CLI | binary `reflectiongenerator` / `dart run tom_reflection_generator` | Generation and checks outside buildkit. |
| Programmatic API | `package:tom_reflection_generator/tom_reflection_generator.dart` | Embedding the pipeline in your own tool. |
| `build_runner` builder | `reflectionGenerator(BuilderOptions)` (`tom_reflection_generator:reflection_generator`) | Projects that use build_runner; not recommended (see [The build_runner builder](#the-build_runner-builder)). |

Other features:

- **Reflection segments and linking**: per-package segments with a manifest
  (fingerprint: the package's sources, the foreign declarations it depends on,
  the reflector's capabilities, the generator and runtime versions); seeds
  linked against every current segment they reach; a stale segment of a `path`
  package is regenerated in place, a stale one from the pub cache is left out
  with a warning. `--no-link` generates the whole program; `--segment-only`
  processes only the package's segment (`--check --segment-only` is the check
  before publishing).
- **`--check`**: compares committed output (seeds, segments, manifests) with
  what the generator emits now, naming each stale file.
- **Nothing changed, nothing written**: an output whose code is unchanged is
  left as it is (its bytes and modification time), and a segment written by
  another generator version is current when this one emits the same code
  (compared in memory, the result recorded under `.dart_tool/`): its files,
  the old `generatorVersion` included, stay. A generator release that emits
  the same code changes no committed file. `--force` rewrites every output
  and stamps this generator's version.
- Analyzer **summary caching** for dependencies, `path` dependencies keyed by
  the content of their sources.
- **`--timings`**: where a run's time went, per phase and per origin of the
  mirrored elements.
- Capability-gated output, a configurable output extension, and a
  `--useAllCapabilities` escape hatch that ignores the declared capabilities
  and emits full metadata.

## Quick start

### In a Tom workspace

Configure the package's `buildkit.yaml` (see [Configuration](#configuration)),
then:

```bash
# Generate in the package
buildkit :reflectiongenerator

# Generate over a tree of packages
buildkit -s <path> -r :reflectiongenerator

# Verify the committed output without writing it
buildkit :reflectiongenerator --check
```

The workspace pipelines `build`, `buildupdate` and `setup` run
`:reflectiongenerator`.

### As the standalone CLI

```bash
# Generate the configured targets of the package in the current directory
reflectiongenerator

# Generate for a single entry point
reflectiongenerator lib/main.dart

# Treat a directory as recursive
reflectiongenerator --all lib/

# Explicit globs (quoted against shell expansion)
reflectiongenerator "lib/**.dart" "test/**_test.dart"

# Self-describe (version + build timestamp, see Versioning below)
reflectiongenerator version
```

Outside a Tom workspace, `dart run tom_reflection_generator <args>` takes the
same arguments.

## Configuration

### buildkit.yaml

The generator reads a `tom_reflection_generator:` section from each project's
`buildkit.yaml`:

```yaml
tom_reflection_generator:
  generate_for:                    # entry points or globs
    - lib/**/*.dart
  reflection_segment: false        # also write the package's reflection segment
  package: tom_reflection          # reflector package whose annotations trigger generation
  extension: .reflection.dart      # output file extension
  use_all_capabilities: false      # emit only declared capabilities
```

### build.yaml (fallback)

A package not set up with buildkit can configure the generator in its
`build.yaml` instead, in the builder's entry: the CLI reads its `generate_for`
patterns and the `reflection_segment` and `extension` options.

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

**Target-resolution precedence** (per project):

1. Targets given on the command line.
2. Otherwise the `generate_for` patterns of the `tom_reflection_generator:`
   section of `buildkit.yaml`.
3. Otherwise the `generate_for` patterns of the builder's entry in
   `build.yaml` (`--config` names another file).
4. If none is present and the package has no reflection segment, the project
   is **skipped**.

### CLI options

Tool-specific options (framework options like `--verbose`/`-v`, `--help`/`-h`,
`--version`, `--nested` and project-traversal flags are contributed by
`tom_build_base`):

| Option | Description |
| ------ | ----------- |
| `--all` | Process directory targets recursively. |
| `--package` | Reflection package whose annotations trigger generation (default `tom_reflection`). No `-p` — `-p` is the standard `--project` traversal flag. |
| `--extension`, `-e` | Output file extension (default `.reflection.dart`). |
| `--config`, `-c` | `build.yaml` path for the fallback configuration (default `build.yaml`). |
| `--useAllCapabilities` | Emit full metadata regardless of declared capabilities. |
| `--check` | Verify committed output instead of writing it; fail on drift. |
| `--force`, `-f` | Rewrite every output, also one whose code is unchanged, and stamp this generator's version into the segment manifests. |
| `--timings` | After the run, print where its time went: per phase, per origin of the mirrored elements, and the library lookups. The output is unchanged. |
| `--segment-only` | Process only the package's reflection segment, not its configured targets; `--check --segment-only` is the check before publishing (see `doc/reflection_generator.md` § Publishing a package with a segment). |
| `--no-link` | Generate the whole program into a seed instead of linking it against the reflection segments of the packages it reaches (see `doc/reflection_generator.md` § Reflection Segments). |
| `--no-cache` | Disable analyzer summary caching for dependencies. |
| `--rebuild-cache` | Force regeneration of all cached summaries. |
| `--show-cache-status` | List which packages have cached summaries, then stop. |
| `--cache-only <package>` | Restrict summary caching to the given package(s) (repeatable). |

> **Summary caching:** caching speeds up repeat runs by reusing analyzer
> summaries of unchanged dependencies (via `tom_analyzer_shared`). If a run in a
> compiled/AOT environment misbehaves on summary discovery, `--no-cache` is the
> reliable fallback while still producing correct output.

### Checking that committed output is current

A generated file that has fallen behind its source is invisible to `dart
analyze` and to the test suites — the stale part is metadata the tests never
read. `--check` is the control for that: it runs the generator and *compares*
the result with what is committed, instead of overwriting it.

```bash
buildkit :reflectiongenerator --check          # this project
reflectiongenerator --check                    # same, without buildkit
```

It exits non-zero and names every file that differs or is missing, and modifies
nothing. The remedy is always an ordinary generate run, followed by committing
the result. `--check --segment-only` checks only the package's segment, the
check before publishing. A check costs a full generation (~20–30 s per package), which is why
it is a deliberate step rather than something run on every save.

## The build_runner builder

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
          - lib/main.dart
        options:
          extension: .reflection.dart   # read by the CLI fallback; the builder ignores it
```

```bash
dart run build_runner build
```

The builder is `auto_apply: dependents` and `build_to: source`, so the
generated files land in the source tree.

## Versioning

`buildkit.yaml` declares a `versioner` block so the compiled binary always
embeds the current version, build number, git commit and build timestamp:

```yaml
versioner:
  variable-prefix: reflectionGen   # → generated class ReflectionGenVersionInfo
```

The `:v` stage runs before `:comp`, regenerating
`lib/src/version.versioner.dart`, so `reflectiongenerator version` reports the
exact build it was compiled from.

## Programmatic usage

Embed the pipeline in your own tool:

```dart
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

Future<void> main() async {
  final resolver = await StandaloneLibraryResolver.create('path/to/project');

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
    true,        // formatted: deprecated, ignored (the generator lays out its output)
    const [],    // extra suppress-warnings
  );
  // Write `source` to outputId.
}
```

For the buildkit-nestable tool surface, import the v2 library instead:

```dart
import 'package:tom_reflection_generator/reflection_generator_v2.dart';
// exposes reflectionGeneratorTool and ReflectionGeneratorExecutor
```

## Architecture

```text
package:tom_reflection_generator/
├── reflection_generator.dart   build_runner builder (not recommended):
│   ├── ReflectionGenerator (implements Builder)
│   └── reflectionGenerator(BuilderOptions) factory
├── reflection_generator_v2.dart  tom_build_base v2 tool surface:
│   ├── reflectionGeneratorTool (ToolDefinition, single-command)
│   └── ReflectionGeneratorExecutor (CommandExecutor)
├── src/generation/             shared generation core: targets, segments, the link session
└── src/reflection_generator/   analyzer infra (StandaloneLibraryResolver, FileId), mirror
                                emission, segments (segment.dart) and linking (link.dart)

bin/tom_reflection_generator.dart  → ToolRunner(reflectionGeneratorTool)  → `reflectiongenerator`
```

The builder and the CLI share the generation core. The CLI's single-command tool routes a `--nested`
invocation to `ReflectionGeneratorExecutor.executeWithoutTraversal`, and a
traversal invocation to `execute` per project.

### Key types

| Type | Responsibility |
| ---- | -------------- |
| `ReflectionGenerator` | The `build_runner` `Builder` (not recommended): maps `.dart` → `.reflection.dart`. |
| `reflectionGenerator(BuilderOptions)` | Builder factory referenced from `build.yaml`. |
| `reflectionGeneratorTool` | `tom_build_base` `ToolDefinition` (single-command) — the CLI surface and its options/help. |
| `ReflectionGeneratorExecutor` | `CommandExecutor` that runs the generation per target / nested invocation. |
| `StandaloneLibraryResolver` | Analyzer-backed resolver that loads libraries outside a build_runner context. |
| `FileId` | Package-relative file identity (`changeExtension`, etc.). |
| `GeneratorImplementation` | The generation core: `buildMirrorLibrary` (a whole program), `buildLinkedMirrorLibrary` (a seed linked against segments) and the segment emission. |
| `SegmentLink` / `SegmentLinkSession` | A segment's manifest as the link step reads it; finding, checking and regenerating the segments a seed reaches. |

## Ecosystem

```text
tom_reflection            runtime mirror library — defines the annotations & capabilities
      ▲ reads its annotations
tom_reflection_generator  THIS PACKAGE — emits *.reflection.dart
      │ builds on
      ├── tom_build_base        v2 tool framework (CLI, nesting, version flags)
      └── tom_analyzer_shared   analyzer summary cache (shared with tom_d4rt_generator)
      ▲ exercised end-to-end by
tom_reflection_test       fixture suite (input + committed expected output)
```

This is the engine-1 generator. The build-time *structural* engine
([`tom_reflector`](../tom_reflector/README.md)) is a separate technology with its
own generator emitting `*.r.dart` — see the repo [`README`](../README.md).

## Further documentation

- Usage guide: [`doc/reflection_generator.md`](doc/reflection_generator.md)
- CLI reference: [`doc/reflectiongenerator_user_reference.md`](doc/reflectiongenerator_user_reference.md)
- Implementation notes: [`doc/reflection_generator_implementation.md`](doc/reflection_generator_implementation.md)
- Analyzer summary caching: [`doc/analyzer_summary_integration.md`](doc/analyzer_summary_integration.md)
- Test status: [`doc/reflection_test_result.md`](doc/reflection_test_result.md)
- Runtime library it generates for: [`../tom_reflection/README.md`](../tom_reflection/README.md)
- Capability gating in action: [`reflection_capability_sample`](../tom_reflection_samples/reflection_capability_sample/README.md)

## Status

- **Version:** 1.15.0.
- **SDK:** Dart `^3.10.4`; `analyzer ^14`.
- **Surfaces:** `reflectiongenerator` CLI (standalone and
  `buildkit :reflectiongenerator`); a `build_runner` builder, not recommended.
- **Verification:** output validated against the
  [`tom_reflection_test`](../tom_reflection_test/README.md) fixture suite, where
  CLI output matches the committed expected output; segments and
  linking by the generator's own suite (a chain and a diamond of fixture
  packages answering as the whole program does). In use across tom_core: eight
  packages with segments, 45 linked seeds.

## License

BSD-3-Clause. Derived from the
[`reflectable`](https://pub.dev/packages/reflectable) package by the Dart team
([`google/reflectable.dart`](https://github.com/google/reflectable.dart),
"Copyright (c) 2015, Dart") — retaining the upstream copyright alongside Tom's
modifications (© 2024–2026 Peter Nicolai Alexis Kyaw), released under the same
BSD-3-Clause terms. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).
