# Reflection Generator

Command-line tool that generates reflection code.

## Overview

The Reflection Generator creates `.reflection.dart` files for Dart files that use the `@reflection` annotation from `tom_reflection`, and a package's reflection segment. It runs as the `reflectiongenerator` command line, with support for glob patterns, configuration in `buildkit.yaml` and batch processing over a tree of packages. build_runner is not used.

## Installation

In a Tom workspace the generator is the shared binary of the binaries layer
`tom_binaries`: `$TOM_BINARY_PATH/<platform>/reflectiongenerator`, run directly
or through buildkit. Outside a Tom workspace, add `tom_reflection_generator` as
a dev dependency and run `dart run tom_reflection_generator`, which takes the
same arguments as the binary.

## Usage

### In a Tom workspace

```bash
# Generate the configured targets of the package
buildkit :reflectiongenerator

# Generate over a tree of packages
buildkit -s <path> -r :reflectiongenerator
```

The workspace pipelines `build`, `buildupdate` and `setup` run
`:reflectiongenerator`. The targets come from the package's `buildkit.yaml`
(see [Configuration](#configuration)).

### Targets

```bash
# Generate the configured targets of the package in the current directory
reflectiongenerator

# Process a single file
reflectiongenerator lib/main.dart

# Process all Dart files in a directory (recursive)
reflectiongenerator --all lib/

# Process files matching a glob pattern
reflectiongenerator "lib/**/*.dart"
```

Targets on the command line replace the configured ones; the package's
reflection segment is still written when it has one. There are no subcommands: a
target that is neither a glob nor an existing file or directory (`build`, a
mistyped path) fails the run with `Target not found` and exit code 1, before
anything is analyzed.

### Command Line Options

| Option | Description |
| ------ | ----------- |
| `<files/patterns>` | Files, directories, or glob patterns to process |
| `--all` | Process directories recursively |
| `--help`, `-h` | Show help message |
| `--package=NAME` | Reflection package name (default: tom_reflection) |
| `-e`, `--extension=EXT` | Output extension (default: .reflection.dart) |
| `-c`, `--config=FILE` | `build.yaml` path for the fallback configuration (default: build.yaml) |
| `--verbose`, `-v` | Enable verbose output |
| `--useAllCapabilities` | Use all capabilities instead of reflector-specified |
| `--check` | Verify committed output instead of writing it (see [Check Mode](#check-mode)) |
| `--force`, `-f` | Rewrite every output, also one whose code is unchanged (see [Unchanged output](#unchanged-output)) |
| `--timings` | After the run, print where its time went (see [Timing Breakdown](#timing-breakdown)) |
| `--segment-only` | Process only the package's reflection segment, not its configured targets (see [Publishing a package with a segment](#publishing-a-package-with-a-segment)) |
| `--no-link` | Generate the whole program into a seed, without linking it against segments (see [Linking a program](#linking-a-program)) |
| `--no-cache`, `--rebuild-cache`, `--show-cache-status`, `--cache-only=PKG` | Analyzer summary caching (see [Reproducibility](#reproducibility)) |

The project-traversal options (`-s`, `-r`, `-p`, ...) come from the tool
framework; `reflectiongenerator --help` lists them all.

### Examples

```bash
# Generate for a single file
reflectiongenerator lib/models/user.dart

# Generate for all files in lib
reflectiongenerator --all lib/

# Generate with custom output extension
reflectiongenerator lib/models/*.dart -e .ref.dart

# Generate using glob pattern
reflectiongenerator "lib/src/**/*_model.dart"

# Verbose output
reflectiongenerator --all lib/ --verbose
```

## Check Mode

`--check` answers one question: **does the committed `*.reflection.dart` still
match what the generator would emit for its source?**

```bash
# Verify this project's committed output
buildkit :reflectiongenerator --check

# Or without buildkit
reflectiongenerator --check
```

Everything up to the final write is an ordinary run — same resolver, same
capabilities, same generated string. Only the last step differs: the string is
compared with the file on disk instead of replacing it. The run exits non-zero
and names every file that differs or is missing, and **modifies nothing**.

### Why it exists

A generated file that has fallen behind its source is invisible to every other
signal. When a reflected parameter was widened from `String?` to `Object?` in
two packages, the generated seeds kept the old type indices and were committed
stale. Measured at the time: `dart analyze` was clean and both suites were fully
green, with identical test counts before and after regeneration. The stale part
is metadata the tests never read.

So "remember to regenerate after changing a reflected signature" was the only
thing preventing a committed mismatch — and a habit is not a control. This is
the control.

### Cost

A check is a full generation run, because comparing against what the generator
*would* emit means actually running it: about 15 s for a tom_core sample's seed
with several hundred reflected classes, most of it the analysis of the entry
point (`--timings` shows where the time goes).
That cost is the reason this is a deliberate step rather than something on every
save.

### Reading a failure

```text
  STALE (differs): lib/src/reflection_entry.reflection.dart
Reflection check FAILED after 21.0s — 1 generated file(s) no longer match
their source, 0 up to date, 0 skipped.
```

The remedy is always the same: run the generator normally and commit the
result. A missing output is reported as stale too — a source that should have a
generated counterpart and has none is the same drift with the same fix.

Comparison is exact, so a difference in layout is reported as drift. That is
deliberate: normalising first would mean guessing which differences are benign,
and a wrong guess hides exactly what this exists to catch. Regenerating settles
it permanently.

## Reflection Segments

A package can have a **reflection segment**: the reflection data of the
classes declared in it, generated once and committed with the package, for a
program to register beside the segments of its other packages
(tom_reflection 1.1.0, `registerReflectionData`). A package opts in under the
generator's options:

```yaml
# buildkit.yaml
tom_reflection_generator:
  reflection_segment: true
```

or, in a package configured through `build.yaml`, `reflection_segment: true`
in the `options` of the builder's entry. A run in the package
(`buildkit :reflectiongenerator` or `reflectiongenerator`) then writes, besides its configured targets:

| File | What it is |
| ---- | ---------- |
| `lib/src/<package>.reflection_segment.dart` | The segment library: `reflectionSegment` (per reflector its `ReflectorData`), `reflectionSegmentMemberSymbols` and `reflectionSegmentName`. It never calls `initializeReflection()`. |
| `lib/src/<package>.reflection_segment.manifest.yaml` | The manifest: the segment's fingerprint. No library imports it, so it never reaches a binary. |

Both are inside `lib/` so pub ships them, and under `src/` so they are not the
package's public API.

### What a segment holds

- **The package's classes only.** For each reflector that covers classes
  declared in the package (annotated ones, and those its quantifiers reach),
  their class mirrors. A covered class of another package is never emitted:
  the segment refers to it by its `Type` (`externalTypes`), as a superclass,
  an interface, a mixin, the type of a field, parameter or return value, or a
  type argument. A private class or an anonymous mixin application of another
  package has no `Type` another library can write; it is treated as not
  covered.
- **Per class, the members its segment can list.** A class's instance members
  stop where its superclass chain reaches a covered class of another package:
  the runtime composes the rest from that class's segment, by name, overrides
  winning. Without type relations a class keeps all its members.
- **Mixin applications** belong to the segment of the class whose superclass
  they are; their `FakeType` names carry the segment's package
  (`..Base with .Greeting@my_package`).
- **No whole-program reflectors.** A reflector with `subtypeQuantifyCapability`
  or a `GlobalQuantifyCapability` / `GlobalQuantifyMetaCapability` covers
  classes because of something elsewhere in the program; it gets no segment,
  and the run says so (`No segment for …`). The manifest lists it under
  `excludedReflectors`.

A program registers the segments of its packages:

```dart
import 'package:tom_reflection/generated.dart' as r;
import 'package:my_package/src/my_package.reflection_segment.dart' as mine;

void main() {
  r.registerReflectionData(
    mine.reflectionSegment,
    memberSymbolMap: mine.reflectionSegmentMemberSymbols,
    segment: mine.reflectionSegmentName,
  );
}
```

A class of another package a segment refers to must be in a registered
segment too: using the reference otherwise raises a `NoSuchCapabilityError`
naming the class and the segment, and its members are not composed into the
classes extending it. Registering the missing segment later is enough.

### The manifest

| Key | What it records |
| --- | --------------- |
| `formatVersion` | The manifest format (1). Raised only when an old reader could misread a new manifest. |
| `package`, `segment` | The package and the segment library's path. |
| `generatorVersion`, `runtimeVersion` | The version of the generator that last changed the segment's code (see [Unchanged output](#unchanged-output)) and the `tom_reflection` version the package resolves. |
| `sourcesHash` | SHA-256 of the package's contributing sources: every `.dart` file under `lib/` except generated reflection files, with its path. |
| `foreignDeclarations`, `foreignDeclarationsHash` | The declarations of other packages the segment's code depends on (the mixins its classes apply, the constants and constructors its default values and metadata name), each with a hash of what the segment relies on (a mixin's member signatures, a constant's value); and one hash over them. A changed foreign constant changes the manifest though the package's own sources did not. |
| `reflectors` | Per reflector: its identity (declaring library URI + class name), its capabilities and their hash, the classes the segment covers (library URI + name), and the foreign `Type`s it refers to. |
| `excludedReflectors` | The reflectors that got no segment, with the reason. |

Every list is sorted and no line names a host, a path outside the package or a
time, so two runs write the same bytes, wherever the package is checked out.

### Checking a segment

`--check` compares the segment and its manifest with what the generator emits
now, as it does for a seed: a stale or missing one is reported `STALE` and
fails the run.

### The segment's imports and the package's dependencies

A segment is a library of its package's `lib/`, and it imports every library
its mirrors name — also the library of an annotation the package only reaches
through a dependency that re-exports it (`meta` through Flutter). An import of a
package the pubspec does not declare under `dependencies:` is refused by
`dart pub publish` and reported by `dart analyze`
(`depend_on_referenced_packages`). Every run that generates or checks a segment
compares its imports with the pubspec (the package itself needs no
declaration, `dev_dependencies` do not count, `dart:` libraries are not
packages) and warns for each package missing:

```text
  WARNING: the reflection segment of my_forms imports package:meta/meta.dart,
  but meta is not among the dependencies of my_forms: add meta to its
  pubspec's dependencies (dart pub publish refuses an undeclared import under
  lib/).
```

The run does not fail; the run's result names the packages with the libraries
imported from them (`ReflectionGenerationResult.segmentUndeclaredImports`).
The remedy is the one the warning names: declare the package.

### How the output is laid out

The generator lays out its output itself; no formatter runs. The reflection
data is one expression of nested constructor calls, lists and maps, and every
bracket group that does not fit in 80 columns is broken:

- a call or a map puts each argument or entry on its own line, so each class,
  member and parameter mirror and each map entry has its own line;
- a list of plain atoms (indices, flags) is filled up to the width;
- a call whose only argument is a list or map hugs it (`r.ReflectorData(<...>[`);
- a short group of plain atoms (`(low, high)`, at most 40 characters) stays on
  one line, even when that line runs past the width;
- the elements are indented two spaces deeper than the line the group starts on.

Only whitespace between tokens is added — string literals and comments are
copied as they are — so the layout cannot change what the code does. It is
deterministic and linear in the size of the output: `--timings` shows it as
`layout (line breaks)`. It is close to what `dart format` writes but not the
same; `dart format` changes a generated file, and a workspace format check
excludes generated files (`.reflection.dart`, `.reflection_segment.dart`).

### Unchanged output

A run that has nothing to change writes nothing:

- A seed or segment whose bytes are what the generator emits is not written,
  so its modification time stays too.
- A segment whose manifest names another generator version, and whose
  fingerprint is otherwise current, is regenerated in memory and compared.
  When the library is the same and the manifest differs at most in
  `generatorVersion`, both files stay as they are, and the segment is current
  for generation, for `--check` and for every seed linking against it.
  `generatorVersion` then names the generator that last changed the code. A
  comparison that found the segment the same is recorded in the project's
  `.dart_tool/tom_reflection_generator/segment_verifications.json`, so the
  next run does not compare it again.
- A segment from the pub cache made by another generator version is linked
  when this generator emits the same code for it; otherwise its classes go
  into the seed, as for any stale published segment.

`--force` (also `buildkit --force :reflectiongenerator`) rewrites every
output and stamps this generator's version into the manifests. With `--check`
it changes nothing: a check judges the code, so a segment of another
generator version with the same code passes, forced or not.

### Publishing a package with a segment

A segment is shipped with its package (it is under `lib/`) and used from the
pub cache, where nothing can regenerate it: a program linked against a stale
published segment leaves it out and generates its classes into the seed again
(see [Linking a program](#linking-a-program)). So the segment must be current
when the package is published:

```bash
reflectiongenerator --check --segment-only
```

checks the segment and its manifest only, not the package's configured targets
(its seeds, which are not what a consumer uses), and fails when either is stale
or missing. `reflectiongenerator --segment-only` regenerates
them. A package without `reflection_segment: true` fails `--segment-only`
("has no reflection segment") instead of passing with nothing checked. In the
Tom workspace, `_bin/publishing/publish_staged.sh` runs this check before it
stages a package, and also requires both files to be committed, since the
staged copy is built from the last commit; it refuses a package whose segment
imports an undeclared package (see
[the segment's imports](#the-segments-imports-and-the-packages-dependencies)).

### Linking a program

A program's seed (`main.reflection.dart` and the like) is **linked** against
the segments of the packages the program reaches, at any depth: chains and
diamonds of packages alike. For each package of a library the entry point
reaches, the generator looks for the manifest under the package's root
(`.dart_tool/package_config.json`), and checks its fingerprint:

1. Without analysis: the manifest format, the generator version, the package's
   sources (`sourcesHash`), and, for a path package, the `tom_reflection`
   version it resolves.
2. Against the program: each reflector's capabilities (`capabilitiesHash`),
   and the foreign declarations the segment depends on, where the program
   reaches their libraries.

A stale segment of a **path** package is regenerated in place before the seed
is (`Regenerating the reflection segment of …`). A stale segment of a package
from the **pub cache** is not written: it is left out with a warning, and its
classes go into the seed. With `--check`, a stale segment is reported `STALE`
and the run fails; the seed is checked as the generation run would write it.

The seed then holds only what no linked segment holds: the program's own
classes, the classes of packages without a segment, SDK, Flutter and
third-party classes (`Object` when a reflector quantifies superclasses), and
classes a package has whose segment does not cover them. Classes a segment
holds are referred to by `Type`, and their members are composed by the
runtime. Its `initializeReflection()` resets the registry, registers the
seed's own data, then every linked segment:

```dart
void initializeReflection() {
  r.data = <r.Reflection, r.ReflectorData>{};
  r.memberSymbolMap = null;
  r.registerReflectionData(
    _data,
    memberSymbolMap: _memberSymbolMap,
    segment: 'my_app:bin/main.dart',
  );
  r.registerReflectionData(
    segment0.reflectionSegment,
    memberSymbolMap: segment0.reflectionSegmentMemberSymbols,
    segment: segment0.reflectionSegmentName,
  );
  // ... one per linked segment ...
}
```

The program's own data comes first because `annotatedClasses` lists the
classes in registration order, and discovery that walks it (services, routes,
beans) lets the first of two classes claiming the same thing win: the
program's own classes come first, as in a whole program's data.

Reflectors that need the whole program (`subtypeQuantifyCapability`, global
quantifiers) are generated into the seed in full, as without segments; a
segment's data for such a reflector is removed before it is registered.

When no package the program reaches has a usable segment, or no segment holds
a class of the program's reflectors, the seed is exactly what the generator
writes without linking. `--no-link` always generates the whole program.

Because a segment holds only its own package's classes and composes inherited
members by name, a change in a package touches only its own segment: a member
added to a base class regenerates that package's segment, and the segments
built on it and the seeds stay as they are.

## Diagnostics

A run that writes a file has not necessarily written a *complete* one. When the
generator meets a construct it cannot render — a private constructor it may not
call, a record type in a reflected type argument — it leaves that piece out and
reports a **SEVERE** diagnostic. The file still compiles; it simply describes
less than the source does.

Those diagnostics are printed to stderr as they happen, and the closing line
counts them:

```text
  SEVERE: [constant.constructor.private] Cannot access private constructor ...
Reflection generation succeeded after 4m 43s — 1 generated, 0 skipped,
225 SEVERE diagnostic(s) in 46 distinct case(s) — the generated mirror is
incomplete.
```

Each distinct message is printed once, however many elements provoke it: one
unsupported construct used across a widget library accounts for hundreds of
records, and printing them all would bury the rest.

Each message opens with a diagnostic id in brackets. The ids that occur, and
what each one means for the mirror:

| Id | What was left out | Closable? |
| -- | ----------------- | --------- |
| `mixin_application.no_such_method` | A member the generator asks of a synthetic mixin application (`S with M`, its own `MixinApplication` element) that the element does not implement. Every member the generator uses is implemented (`thisType` included), so no run reports it; one that does names the member. | Yes: implement the member in `mixin_application.dart` (`test/mixin_application_test.dart` holds the applications to no SEVERE). |
| `type.reflected_type_args.unsupported_nested` | `reflectedTypeArguments` for a type whose arguments contain a record or function type that names a type parameter (`(double, T)`, `T Function()`). A closed record or function type argument (`(double, int)`, `void Function()`, nested at any depth, with named fields and `required` named parameters) is reflected and not reported. | No: a type that names a type parameter cannot be written in the generated library, as a bare type parameter cannot. The message stays SEVERE. |
| `constant.constructor.private` | A constant — typically a parameter's default value — built by a private constructor, e.g. Flutter's `const _UnspecifiedTextScaler()`. | No: the generated library cannot call a constructor private to another library. The mirror reports that parameter's default value as `null`. |
| `constructor.name.private` | A constructor of a private class reached through a public type's hierarchy, e.g. `dart:core`'s `_StringStackTrace`. | No, for the same reason: the constructor is still listed, but invoking it through the mirror (`newInstance`) yields `null`. |

The two private cases are a property of Dart, not of the generator, and come
from the SDK and Flutter rather than from Tom code. They are reported anyway,
because a default value missing from a mirror is the kind of omission that is
only harmless when somebody knows about it.

A severe does **not** fail the run. It is a statement about coverage, not about
correctness of what was emitted, and a project may legitimately reflect over
code with constructs the generator does not support. What it must never be is
invisible: for a long while nothing subscribed to the generator's logger at all,
so a run could silently drop a constructor's default value — together with the
imports that existed only to render it — and still report success. That is how
`tom_flutter_form_test`'s committed mirror came to differ from its own
regeneration by 143k lines with no explanation on record.

### Reproducibility

Generation is a function of the sources. In particular it does not depend on
whether a given dependency happened to be served from the analyzer summary cache
on this run: where a construct is reachable both from a library's source AST and
from the element's own serialized data, the generator reads whichever is
available and emits the same text either way. `--rebuild-cache`, a warm cache
and `--no-cache` produce byte-identical output, which is what makes `--check` a
meaningful gate rather than a report on cache state. A double literal is written
as its value (`0.001` for `1e-3`), the form a summary keeps. Project files are
named with `/` on every platform, so the same sources give the same bytes on
macOS, Linux and Windows.

The cache holds hosted and SDK packages, and path dependencies keyed by the
content of their sources (their `pubspec.yaml` and `lib/`): an edit to a path
dependency gives it, and every package depending on it, a new summary, so the
first run after the edit already reads the new sources. Tests hold both:
`test/path_dependency_edit_test.dart` adds a reflected class to a path
dependency, generates once and requires the class, and compares the mirror with
an uncached run's; `test/summary_reflector_test.dart` generates a mirror with
and without the reflectors' source AST.

## Timing Breakdown

`--timings` measures a run and prints, after it, where its time went. It only
measures: the generated output is byte-identical with and without it, and a
`--check` with `--timings` gives the same verdict.

```bash
reflectiongenerator --check --timings
```

The report has three parts:

- **Per phase**: dependency resolution, the summary cache stage, analysis
  context creation, entry-point resolution, world computation, the class-set
  closure of the quantifiers, mirror generation with its parts (metadata
  extraction, constant and default-value extraction, type codes), the two
  lookups the mirror generation makes (`_getResolvedLibrary`,
  `_getDeclarationAst`), import collection, layout and writing. Each phase
  shows its *self* time (nested phases taken out; the self times add up to the
  total) and its *inclusive* time.
- **Per origin of the mirrored element**: own package, `path` package, `hosted`
  package, git package, SDK (`dart:*`, `package:flutter`), with the number of
  class, member, parameter and type-variable mirrors and their generation time.
  The origin comes from the project's `pubspec.lock`.
- **Lookups**: how often each of the two lookups ran, and for how many distinct
  libraries.

```text
Phase                                       Calls  Self s  Self %  Inclusive s
------------------------------------------  -----  ------  ------  -----------
...
entry-point resolution                          1    7.17  44.5 %         7.17
...
resolved-library lookup                       226    1.39   8.6 %         1.39
declaration-AST lookup                      21136    1.59   9.9 %         1.59
...
Origin                 Classes  Members  Parameters  Type vars  Seconds  ...
path package               335     2815        3134         41     3.10  ...
SDK (dart:*, flutter)      417     7601        6146         34     0.29  ...

Lookups
  _getDeclarationAst: 21136 call(s), 201 distinct libraries
  _getResolvedLibrary: 17262 call(s), 226 distinct libraries
```

Each library is resolved once per run. The **Lookups** lines count the
requests. `resolved-library lookup` counts the resolutions that ran, so its
calls equal the distinct libraries of `_getResolvedLibrary`.
`declaration-AST lookup` counts every request: the resolver answers all but the
first per library from what it resolved before, which is why 21,136 of them
take 1.6 s.

## Glob Patterns

The generator supports standard glob patterns:

| Pattern | Description |
| ------- | ----------- |
| `*.dart` | All Dart files in current directory |
| `**/*.dart` | All Dart files recursively |
| `lib/**/*.dart` | All Dart files under lib |
| `lib/src/*_model.dart` | Files ending in _model.dart in lib/src |
| `{lib,test}/**/*.dart` | All Dart files in lib or test |

## Configuration

Configure the generator in the `tom_reflection_generator:` section of the
package's `buildkit.yaml`:

```yaml
tom_reflection_generator:
  generate_for:
    - lib/main.dart
  reflection_segment: true
  package: tom_reflection
  extension: .reflection.dart
  use_all_capabilities: false
```

### Configuration Options

| Option | Type | Description |
| ------ | ---- | ----------- |
| `generate_for` | List | Entry points or glob patterns to generate for |
| `reflection_segment` | bool | Also write the package's reflection segment and manifest (see [Reflection Segments](#reflection-segments)) |
| `package` | String | Reflection package whose annotations trigger generation (default `tom_reflection`) |
| `extension` | String | Output file extension (default `.reflection.dart`) |
| `use_all_capabilities` | bool | Emit full metadata regardless of declared capabilities |

Command-line targets and options win over the configuration.

### build.yaml fallback

A package whose `buildkit.yaml` has no `tom_reflection_generator:` section
(a package not set up with buildkit) is configured in the builder's entry of
its `build.yaml`: the generator reads its `generate_for` and the
`reflection_segment` and `extension` options.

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

A package with neither has nothing to generate and is skipped.

## File Processing

### What Files Are Processed

The generator processes Dart files that:

1. End with `.dart`
2. Contain `@Reflectable()` or similar annotations
3. Import from `tom_reflection`

### What Files Are Excluded

- `*.reflection.dart` (generated files)
- `*.g.dart` (files generated by other code generators)
- Files in excluded directories:
  - `.dart_tool/`
  - `build/`
  - `.git/`

### Generated Output

For each source file `lib/models/user.dart`, the generator creates:

```text
lib/models/user.reflection.dart
```

The generated file contains:

- Mirror class implementations
- Reflection metadata
- Type descriptors
- Capability implementations

One generated file is valid on every platform the package compiles for. That
holds for `dart:ui` too, whose native and web implementations declare different
statics: classes from `dart:ui` get no static accessors, because a typed
reference to a native-only static would stop the mirror compiling for the web.
Their instance accessors are emitted as usual.

## Capabilities

Reflection capabilities control what metadata is generated:

| Capability | Description |
| ---------- | ----------- |
| `invokingCapability` | Method invocation |
| `declarationsCapability` | Class/member declarations |
| `instanceMembersCapability` | Instance field access |
| `staticMembersCapability` | Static member access |
| `metadataCapability` | Annotation metadata |
| `typeCapability` | Type information |

Use `--useAllCapabilities` to include all capabilities regardless of reflector specification.

## Programmatic Usage

```dart
import 'package:tom_reflection_generator/tom_reflection_generator.dart';

Future<void> main() async {
  final resolver = await StandaloneLibraryResolver.create('/path/to/project');

  try {
    final implementation = GeneratorImplementation();
    final code = await implementation.buildMirrorLibrary(
      resolver,
      FileId('my_package', 'lib/models/user.dart'),
      FileId('my_package', 'lib/models/user.reflection.dart'),
      await resolver.libraryFor(
        FileId('my_package', 'lib/models/user.dart'),
      ),
      await resolver.libraries,
      true,
      const [],
    );

    await File('/path/to/project/lib/models/user.reflection.dart')
        .writeAsString(code);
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

## Troubleshooting

### "Could not find project root"

Ensure you're running from within a Dart project with a `pubspec.yaml`:

```bash
cd /path/to/project
reflectiongenerator lib/main.dart
```

### "No annotated elements found"

Ensure your files contain `@Reflectable()` annotations:

```dart
import 'package:tom_reflection/tom_reflection.dart';

@Reflectable()
class MyClass {
  String name;
}
```

### "Import not resolved"

Run `dart pub get` before generating reflection code.

## See Also

- [Reflection Generator Implementation](reflection_generator_implementation.md)
- [Tom Reflection Package](../../tom_reflection/README.md)
- Compare Mirrors Utility (archived with the old build tools: `_ai/quests/tom_deploy/archived_tom_build_stack/docs/userguides/compare_mirrors.md`)
