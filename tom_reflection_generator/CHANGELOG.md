# Changelog

## Unreleased

### Changed — `--timings` on tom_analyzer_shared's `PhaseTimings`

- The phase mechanics of `--timings` (nested phases with self and inclusive
  time, counted lookups, the phase table) are tom_analyzer_shared 0.16.0's
  `PhaseTimings`, shared with tom_d4rt_generator; this generator keeps its
  phases, its element origins, its mirror kinds and their tables. The report
  and the generated output are unchanged. A lookup's distinct libraries are
  `GenerationTimings.lookups[...].keys` (`CountStats`). The
  tom_analyzer_shared floor moves to 0.16.0.

## 2.1.1

### Fixed — a segment using another package's generic annotation class links (reflection rfxseg1)

- A segment whose metadata names a generic class of another package
  (`@TomEndpoint(...)`, `TomEndpoint<requestType, resultType>`) was stale in
  every program linking it, also right after it was regenerated: the
  manifest hashed the constructor as the code uses it, instantiated
  (`TomEndpoint<Object, Object>(...)`), and the link check hashed it as
  declared. Both now hash the declaration; regenerating a segment written by
  an earlier version records the new hash. A change of the constructor
  still makes the segment stale.

## 2.1.0

### Changed — the generator declares `--force`

- `--force` / `-f` is declared (it was read from tom_build_base's global
  `--force` without being declared). On tom_build_base 2.61.0 a tool refuses
  an option it does not declare, and buildkit forwards its `--force` to
  `:reflectiongenerator` only because it is declared (build_tom unkopt1,
  RGOPT-1..2).

## 2.0.0

### Removed — the deprecated API (reflection reflmajor2)

- The `formatted` parameter of `GeneratorImplementation.buildMirrorLibrary`,
  `buildLinkedMirrorLibrary` and `buildSegmentLibrary`: ignored since 1.17.0,
  when the generator began laying out its output itself (`code_layout.dart`).
  Callers drop that argument; the rest keep their order.
- `package:tom_reflection_generator/cli.dart` and `runReflectionGeneratorCli`,
  deprecated since 1.16.0: use `runReflectionGenerator` from
  `package:tom_reflection_generator/reflection_generator_v2.dart`. The
  `tom_reflection_generator.dart` barrel no longer exports it.

The generated code is the same as with 1.19.x.

## 1.19.4

### Fixed — `--help` prints the `generate_for` glob as written (build_tom helpglob1)

- The help footer's `buildkit.yaml` example printed `- lib//.dart`: console
  markdown took the glob's asterisks for emphasis. The glob is a code span
  now, which tom_build_base 2.60.0 writes literally on every help path
  (RGHELP-1); the example also lists `reflection_segment`.

## 1.19.3

### Fixed — the run summary counts a segment the linker regenerated (reflection openrefl2)

- A stale path segment the linker regenerated while linking a seed was
  written but not counted: a package whose own segment was stale reported
  `0 generated, 6 unchanged` after writing its segment (the segment step then
  found it current and counted it as unchanged). Each segment the linker
  writes now counts once as generated, the package's own included, and is
  not counted again by the segment step.

## 1.19.2

### Fixed — the same bytes on every host and with or without the summary cache (reflection reflseghost1)

- A double literal (a default value, a constant argument) was written as its
  source text (`1e-3`) when its library was analysed from source and as its
  value (`0.001`) when it came from an analyzer summary. What the summary
  cache holds differs between hosts and runs, so the same sources gave
  different seeds (Flutter's `Tolerance` defaults, `1e-3` on one host and
  `0.001` on another). A double literal is now written as its value on both
  paths, also under a prefix operator (`-1e-3` as `-0.001`); `- -1` keeps its
  space (it failed an assertion before).
- The stale, would-write and failed files a run reports, and its progress
  lines, name project files with `/` on every platform (`lib\src\...` on
  Windows before).
- An output's name replaced every `.dart` in its path (a project under
  `with.dart.folder` wrote into `with.reflection.dart.folder`); only the
  extension is replaced now.
- The segment fixture packages have defaults in exponent form and a seed
  linked against the segments; `test/segment_generation_test.dart` checks a
  seed generated from source and from summaries is byte-identical and, with
  `TOM_SEGMENT_DIGESTS=1`, prints the outputs' digests for a comparison
  across hosts (identical on macOS, Linux and Windows).

## 1.19.1

### Fixed — seeds generated on Windows import their subfolders by the right path (reflection winrelimport1)

- A `FileId`'s path came from the platform's `relative`, so on Windows it
  held `\`. The import of a file in a subfolder of the generated file's
  folder was then computed against one unsplit segment and came out relative
  to the package root: `example/run_all_samples.reflection.dart` imported
  `example/samples/...` (resolving to `example/example/...`) and did not
  compile. `FileId.forFile` stores the path with `/` on every platform and
  `FileId.importPathFrom` gives the import relative to the generated file; the
  standalone resolver tests a file against the project root with `isWithin`
  (a drive letter in either case). Seeds generated on Windows and POSIX are
  now byte-identical.

## 1.19.0

### Added — record and function types as reflected type arguments (reflection tcextensionb52)

- A record or function type in a type argument made the whole type
  unsupported: SEVERE `[type.reflected_type_args.unsupported_nested]` and no
  `reflectedTypeArguments` (and a field typed `Box<(double, int)>` got
  `Box<dynamic>` as its reflected type). A closed one, naming no type
  parameter, is now written into the generated library
  (`const m.TypeValue<(double, int)>().type`, a typedef for a generic function
  type) and reflected, at any depth: positional and named record fields,
  `(int,)`, optional and `required` named function parameters, a `?` inside
  it. Its top-level `?` is dropped, as for a class type (`Box<int?>` reflects
  `int`). One that names a type parameter (`(double, T)`, `T Function()`)
  stays unsupported and SEVERE, now saying so.
- Also fixed while there: a function type's `required` named parameters lost
  `required` (another type), a nullable function type inside another type lost
  its `?`, and a function type naming a free type variable counted as closed.
- Tests: `test/record_function_type_arguments_test.dart` (RGRECFN-1/2);
  tom_reflection_test's `record_function_type_arguments_test.dart` checks what
  the runtime answers. tom_reflection needs no change: a `Type` is enough.

## 1.18.1

### Fixed — a mixin application's `thisType` (reflection tcextensionb51)

- The synthetic mixin application (`S with M`) the generator mirrors is an
  analyzer element of its own (`MixinApplication`), whose missing members go
  to `noSuchMethod`: SEVERE `[mixin_application.no_such_method] Missing
  MixinApplication member: Symbol("thisType")` and a null answer. Naming a
  class mirror's type asked every application for `thisType`: 61 SEVERE
  diagnostics over the workspace's reflection packages (36 in
  tom_flutter_ui_forms' segment), each making a run report "the generated
  mirror is incomplete". `thisType` is implemented (no type arguments, not
  nullable); the generated code is unchanged. `test/mixin_application_test.dart`
  (RGMIX-1/2) holds single and chained applications to no SEVERE.

## 1.18.0

### Added — a segment's import of an undeclared package is reported (reflection rgsegdeps1)

- A reflection segment imports every library its mirrors name, also the
  library of an annotation a dependency only re-exports (`meta` through
  Flutter). An import of a package the pubspec does not declare under
  `dependencies:` is refused by `dart pub publish` and reported by `dart
  analyze`. Every run that generates or checks a segment now warns for each
  such package, naming the libraries imported from it:
  `WARNING: the reflection segment of <package> imports <libraries>, but <dep>
  is not among the dependencies of <package>: add <dep> ...`. The run does not
  fail.
- `ReflectionGenerationResult.segmentUndeclaredImports` and
  `ReflectionSegmentOutcome.undeclaredImports` carry them (package to
  libraries); `undeclaredSegmentImports(projectRoot, segmentLibrary)` computes
  them. `dev_dependencies` do not count; the package itself needs no
  declaration.
- `doc/reflection_generator.md` § The segment's imports and the package's
  dependencies, user reference § 8.3; `test/segment_dependencies_test.dart`
  (RGSEGDEP-1/2).

## 1.17.1

### Fixed — a generation run reports no STALE for a segment it regenerates (reflection reflfmt1)

- Whether a linked segment of another generator version still has the same
  code is decided by a check-only comparison; that comparison printed
  `STALE (differs)` for the segment's files, in a generation run that then
  regenerated them. Read by a person, or by a tool that collects `STALE`
  lines (tom_core's seed sweep with `--regenerate`), it was a false verdict.
  The comparison is quiet now: `applyGeneratedOutput` and
  `processReflectionSegment` take `quiet` (RGKEEP-8).

## 1.17.0

### Changed — the generator lays out its output itself; no formatter (reflection reflfmt1)

- The output is no longer run through dart_style's `DartFormatter`. The
  emitter's code goes through `layoutGeneratedCode` (`code_layout.dart`): every
  bracket group that does not fit in 80 columns is broken — a call or map one
  argument or entry per line (each class, member and parameter mirror and each
  map entry on its own line), a list of plain atoms filled to the width, a sole
  list or map argument hugged, a short group of atoms kept on one line — with
  two-space indentation. Only whitespace between tokens is added; string
  literals and comments are copied as they are. The pass is linear and
  deterministic. Formatting took a fifth of a run over the tom_core packages;
  every committed seed and segment changes once (regenerate them).
- `REFLECTION_FORMATTER_LANGUAGE_VERSION` is no longer read, and the
  `dart_style` and `pub_semver` dependencies are gone. The `--timings` phase
  `formatting (DartFormatter)` is now `layout (line breaks)`.
- `formatted` stays deprecated and ignored in `buildMirrorLibrary`,
  `buildLinkedMirrorLibrary` and `buildSegmentLibrary`; it is removed in the
  next major version. This reverses 1.15.0's always-formatted output.

## 1.16.0

### Changed — one command line; a target that names nothing fails (reflection rgcli1)

- A target that is neither a glob nor an existing file or directory fails the
  run with `Target not found: <target>` and exit code 1, before the summary
  stage; it used to print a warning, generate nothing and exit 0, so a
  mistyped path read as success in a script. `collectTargetFiles` takes an
  optional `notFound` list; `ReflectionGenerationResult.missingTargets` names
  them.
- The legacy runner (`lib/src/cli/runner.dart`) and its `build` / `generate`
  commands are gone. The `reflectiongenerator` command line
  (`dart run tom_reflection_generator`) has no subcommands: generating from the
  configuration is the command without targets, and `build` is now a target
  that names nothing. `runReflectionGenerator` (in
  `reflection_generator_v2.dart`) runs the command line from code;
  `runReflectionGeneratorCli` (`cli.dart`) runs it too and is deprecated,
  removed in the next major version.
- The target-collection timing phase is reported before the summary stage,
  where it now runs.
- `doc/reflectiongenerator_user_reference.md` § 9.2 shows
  `runReflectionGenerator`; the targets sections say that there are no
  subcommands. `test/cli_documented_commands_test.dart` runs the documented
  command lines through the package's own bin.

## 1.15.0

### Changed — the output is always formatted (build_tom reflbin4)

- `GeneratorImplementation.buildMirrorLibrary`, `buildLinkedMirrorLibrary`
  and `buildSegmentLibrary`: the `formatted` argument is deprecated and
  ignored; the output is always formatted with dart_style. Every caller
  passed `true`, and the build_runner builder never read its `formatted`
  option, so generated files do not change. `formatted: false` used to
  return the code unformatted. The argument is removed in the next major
  version.
- The `formatted` option is gone from the documented `build.yaml` options
  and from `--help`; `doc/reflection_generator.md` says how the output is
  formatted and what it costs.

## 1.14.2

### Documentation

- The tool's description (`reflectiongenerator --help`, and the
  `:reflectiongenerator` entry of `buildkit --help`) says that build_runner
  is not used: buildkit runs the generator as `:reflectiongenerator`.

## 1.14.1

### Fixed — `--check` with `--force` judges the code (build_tom reflbin2)

- `--check --force` reported a segment of another generator version as stale
  when its code was the same, because `--force` made the version stamp count.
  buildkit forwards `--force` (`buildkit --force :reflectiongenerator --check`
  runs the step although its inputs are unchanged), so the check failed. A
  check now ignores `--force`: the segment is current there when its code is
  the same, its own and one a seed links against.

## 1.14.0

### Changed — a run that has nothing to change writes nothing (build_tom reflbin1)

- **An unchanged output is not written.** A seed or segment whose bytes are
  what the generator emits keeps its file and its modification time; the run
  reports it as unchanged (`N generated, M unchanged, ...`).
- **A generator version alone is no longer stale.** A segment whose manifest
  names another `generatorVersion`, its fingerprint otherwise current, is
  regenerated in memory and compared. When the library is the same and the
  manifest differs at most in `generatorVersion`, both files stay as they
  are, and the segment is current for generation, `--check` and every seed
  linking against it. Before, every generator release made every segment
  stale: each manifest was rewritten and every `--check` failed until the
  packages were regenerated. `generatorVersion` now names the generator that
  last changed the code. A comparison that found a segment the same is
  recorded in the project's
  `.dart_tool/tom_reflection_generator/segment_verifications.json`.
- **Segments from the pub cache** made by another generator version are linked
  when this generator emits the same code for them; otherwise their classes go
  into the seed, as before.
- **`--force`** (`-f`, also `buildkit --force :reflectiongenerator`) rewrites
  every output and stamps this generator's version into the manifests.
- A failed `--check` names `buildkit :reflectiongenerator` as the remedy.

## 1.13.3

### Changed — a linked seed registers its own data first

A linked seed's `initializeReflection()` registers its own data and then the
segments (it registered the segments first). `annotatedClasses` lists classes
in registration order, and discovery that walks it — services, routes, beans —
lets the first of two classes claiming the same thing win: with the segments
first, a framework server's route mounted before the program's own of the same
path (tom_core's `core_server_sample`: the framework's `/health` answered
instead of the sample's). The program's own classes come first again, as in a
whole program's data. Regenerate linked seeds.

## 1.13.2

### Fixed — a segment's own lint in `lib/`

A segment lives in its package's `lib/`, where `prefer_relative_imports` asks
for relative imports; the segment imports the package's libraries by their
`package:` URIs. It now carries `// ignore_for_file: prefer_relative_imports`
beside its other generated-code ignores. Seeds are unchanged.

## 1.13.1

### Fixed — reflected types of classes held by another segment

In a segment, and in a seed linked against segments, a field's
`reflectedType`, a method's `reflectedReturnType` or a parameter's
`reflectedType` whose type is a class held by another segment answered another
type of the data (an instantiation such as `List<String>`): the index into
`ReflectorData.types` was taken from the class's type-mirror index, which
counts past the data's own type mirrors into `externalTypes`, while `types`
continues with the reflected types after the emitted classes. Such a class's
`Type` is now written into `types` as a reflected type. Type mirrors were not
affected (`VariableMirror.type` answered the right class). Whole-program
output is unchanged. Regenerate segments and linked seeds written by 1.12.0 or
1.13.0.

## 1.13.0

### Added — `--segment-only`

`--segment-only` processes only a package's reflection segment, not its
configured targets: `--check --segment-only` is the check a package's segment
gets before the package is published (a published segment cannot be
regenerated in a consumer's pub cache), `--segment-only` alone regenerates it.
A package without `reflection_segment: true` fails it, naming the setting,
instead of passing with nothing checked.

## 1.12.0

Requires tom_reflection 1.1.0 (the runtime's segment registry).

### Added — a program's seed is linked against the segments it reaches

A seed's generation finds the reflection segment manifests of every package the
program reaches, at any depth, and checks each fingerprint: without analysis
(format, generator version, sources hash, the runtime a path package resolves)
and against the program (each reflector's capabilities, the foreign
declarations a segment depends on). A stale segment of a path package is
regenerated in place first; a stale one from the pub cache is left out with a
warning and its classes go into the seed; `--check` reports a stale segment
and fails. The seed then holds only what no linked segment holds (the
program's own classes, classes of packages without a segment, SDK and
third-party classes, classes a segment does not cover), refers to the rest by
`Type`, and its `initializeReflection()` registers every linked segment and
then its own data. Reflectors that need the whole program are generated in
full. Without a usable segment the seed is byte-identical to before;
`--no-link` (`ReflectionGenerationOptions.link: false`) turns linking off.
A linked program answers exactly as its whole-program seed does (tested over
a chain of three packages and a diamond).

### Added — a package's reflection segment and its manifest

With `reflection_segment: true` (in `build.yaml` builder options or the
`buildkit.yaml` `tom_reflection_generator:` section) a run also writes
`lib/src/<package>.reflection_segment.dart` and
`lib/src/<package>.reflection_segment.manifest.yaml`. The segment holds, per
reflector, the classes declared in the package; covered classes of other
packages are referred to by `Type` (`externalTypes`), members a class inherits
from another package's class are left to the runtime to compose, mixin
applications carry the package in their `FakeType` names, and reflectors with
`subtypeQuantifyCapability` or a global quantifier get no segment. It exports
`reflectionSegment`, `reflectionSegmentMemberSymbols` and
`reflectionSegmentName` for `registerReflectionData` and never initializes
reflection. The manifest records the fingerprint: format version, generator
and runtime versions, a hash of the package's sources, the foreign declarations
the segment depends on, and per reflector its identity, capabilities, classes
and foreign types. `--check` reports a stale or missing segment like a stale
seed. Requires tom_reflection 1.1.0. Whole-program generation is unchanged.

## 1.11.0

### Changed — path dependencies come from the summary cache, keyed by content

With the cache on, the path dependencies of a project are summarised too
(tom_analyzer_shared 0.14.0, `cachePathDependencies`), each keyed by a hash of
its `pubspec.yaml` and `lib/` sources. A tom_core sample analysed its framework
packages from source on every run; now it reads their summaries. Measured on
the tom_core Flutter sample: 16 s to 4.7 s per run, the output byte-identical
to `--no-cache`.

### Fixed — the first generation after a path dependency changed was stale

An edit to a path dependency now gives it a new summary name, so the first run
after the edit reads the new sources. `test/path_dependency_edit_test.dart`
adds a reflected class to a path dependency, generates once and requires the
class, and compares the result with an uncached run.

## 1.10.1

### Fixed — a reflector from a hosted package works with the summary cache

A reflector declared in a package the summary cache serves (a hosted
dependency, e.g. `tomReflector` in `tom_core_kernel_base`) has no source AST,
and reading its capabilities from its constructor's superinitializer failed
with a cast error; such projects had to run with `--no-cache`. The capabilities
are now read from a constant instance of the reflector (the annotation naming
it, or a `const` variable of its library). The output is the same as with
`--no-cache`: the Tom Secrets relay's seed generates identically, in 3.7 s
instead of 18.1 s.

## 1.10.0

### Changed — each library is resolved once per run: about ten times faster

The generator asks for the resolved library of every element it mirrors (its
metadata, its constant default values, its declaration's AST), and it resolved
the declaring library again for each request: the tom_core Flutter sample
resolved 201 libraries 21,136 times and 226 libraries 17,262 times, about 91 %
of the run. The resolver now keeps each resolved library for the run it serves
(`StandaloneLibraryResolver`), and `_getResolvedLibrary` keeps its answer per
resolver and library. Measured on the tom_core samples: the Flutter seed from
191 s to 16 s, the server seed from 140 s to 15 s. The output is unchanged; the
committed seeds check up to date.

### Changed — the reflection-use check reads the entry point's libraries first

Whether a target uses the reflection package was answered by resolving every
library of the analysis context (about a second per run). The libraries the
entry point reaches answer it first now, which is the same answer whenever they
name the package; the full scan runs only when they do not.

### Added — `--timings`: where a generation run spends its time

`--timings` prints, after the run, the time per phase (self and inclusive, so
the self times add up to the total), the mirror-generation time per origin of
the mirrored element (own package, `path` package, hosted package, SDK), and how
often the generator resolved a library or looked up a declaration, for how many
distinct libraries. It measures only: the output is byte-identical with and
without it. On the tom_core samples it showed that about 91 % of a seed's time
goes to resolving the same libraries again, once per mirrored element.

### Fixed — a configured target is found when the run starts outside the project

A target from `build.yaml` or `buildkit.yaml` (`lib/reflection_seed.dart`) was
resolved against the current directory. A run over a project from elsewhere
(`-s <project>`, a buildkit traversal) reported `Target not found`, generated
nothing and exited 0. Configured plain paths are now anchored to the project;
globs and command-line targets are unchanged.

## 1.9.2

### Fixed — the `--check` remedy names a command that exists

A `--check` that finds stale files ends by naming the remedy. It named
`dart run tom_reflection_generator build`, which the package's own executable
reads as a target called `build`: it warns `Target not found: build`, generates
nothing and exits 0. The line now names `dart run tom_reflection_generator`
with no arguments, which generates from `build.yaml`.

## 1.9.1

### Fixed — an extension type no longer replaces the mirror of its representation type

An extension type erases to its representation type at run time and has no
`Type` of its own. The generator gave one reached through a type annotation a
class mirror all the same; that mirror carried the representation type's `Type`
and, registered after that type's own mirror, replaced it. `reflectType(String)`
answered an extension type over `String`, and so did the type argument of every
`List<String>` field — `typeArguments.first.simpleName` was the extension type's
name. Over a reflected class, a collection field of that class read its element
class, and so its constructor, from the extension type.

Extension types are no longer covered: they are left out wherever classes enter
a reflector's domain (annotated or quantified classes, the type-annotation,
subtype and superclass closures), with a fine log line
`class_domain.extension_type`. That also avoids a crash on an extension type's
primary constructor (`PrimaryConstructorDeclarationImpl` is not a
`FormalParameter`). `test/extension_type_test.dart` (ET-1 to ET-4) generates a
fixture with extension types over `String` and over a reflected class and runs
a program against its mirror.

## 1.9.0

### Changed — runs on analyzer 14

The generator depends on `analyzer: ^14.5.0` (from `^10.0.0`), `build`
`>=4.0.3 <6.0.0` and `tom_analyzer_shared >=0.8.0`. Consumers on analyzer 10
keep resolving 1.8.x.

- Argument lists hold `Argument`s: a named argument is a `NamedArgument`
  (`name: value`), no longer a `NamedExpression`; every argument's value is
  read through `argumentExpression`.
- A parameter's default value is read from its `defaultClause`
  (`DefaultFormalParameter` is gone).
- Whether an element is synthetic is read per element kind from
  `isOriginDeclaration` (`Element.isSynthetic` is gone); the generator's own
  `MixinApplication` keeps its `isSynthetic`.
- A capability expression is evaluated by the analyzer's public
  `Expression.computeConstantValue()` instead of the internal constant
  evaluator and `ReferenceFinder`, which in analyzer 14.5 visits only the V2
  AST and failed on the V1 nodes the generator holds.

## 1.8.3

### Fixed — an extension type no longer replaces the mirror of its representation type (analyzer-10 line)

The 1.9.1 fix on the analyzer-10 line, released from the branch
`release/tom_reflection_generator-1.8.x` for consumers that cannot move to
analyzer 14 (a Flutter package, whose SDK pins `meta` below what analyzer 14
needs). Extension types are left out wherever classes enter a reflector's
domain; `test/extension_type_test.dart` (ET-1 to ET-4).

## 1.8.2

### Fixed — a Flutter mirror compiles for the web

`dart:ui` is implemented twice, by the native engine and by the web engine, and
the two do not declare the same statics: the native one has enum values
(`ImageByteFormat.rawExtendedRgba128`, `TargetPixelFormat.rFloat32`) and a
settable static field (`SemanticsFlags.none`) the web one lacks. A Flutter
package's mirror reaches `dart:ui` classes through its widget and form types,
and the generator emitted a typed static accessor for every static it saw — so
the mirror compiled natively and failed `flutter build web` with "Member not
found". Classes declared in `dart:ui` now get no static accessors; their
instance accessors, emitted over `dynamic`, are unchanged. Nothing reflects a
`dart:ui` static, so nothing is lost, and one mirror is valid on every
platform. Found building `advanced_app_client` for the web.

## 1.8.1

### Fixed — a target the analysis options exclude generates again

From analyzer 10.2 on, a file the project's `analysis_options.yaml` excludes
belongs to no analysis context when only the project root is included, so
resolving it threw "Unable to find the context" and the target failed. A
reflection root is often exactly such a file: a workspace-wide
`**/test/**/fixtures/**` exclude covers `tom_core_server`'s
`test/fixtures/reflection_fixture.dart`, which stopped generating on an
analyzer upgrade with no change to the project. The targets are now collected
before the resolver is built and passed to it, and each is named in the
collection's included paths, where an exclude does not reach.
`test/excluded_target_test.dart` generates an excluded fixture with and
without the summary cache.

## 1.8.0

### Fixed — a bounded generic's constructor closure compiles for every consumer

Each constructor is emitted as a closure with untyped parameters, e.g.
`(low, high) => b ? prefix1.NumRange(low, high) : null`. The arguments are
therefore `dynamic`, and below Dart 3.7 inference picks `dynamic` for a
bounded type parameter — violating `T extends num` — so the analyzer reported
TYPE_ARGUMENT_NOT_MATCHING_BOUNDS and COULD_NOT_INFER and the generated
library did not compile. A generated library is analyzed at its consumer's
language version, so a package declaring `sdk: '>=3.0.0'` met the errors while
the generator's own suite, at 3.10, never did.

A class with a bounded type parameter is now instantiated at its bounds:
`NumRange<num>(low, high)`, `Numbers<List<num>>.of(values)`, with `dynamic` for
an unbounded parameter beside a bounded one. That compiles on every language
version and is what inference using bounds chooses anyway. A class with no
bounded parameter is emitted as before; so is one whose bound names its own
type parameters (`T extends Comparable<T>`), which has no closed instantiation
to spell. `test/bounded_generic_constructor_test.dart` analyzes the generated
library both as generated and under a `// @dart=3.6` override.

## 1.7.0

### Fixed — a locked package the pub cache cannot supply is named, not silently dropped (scf14)

The generator reads resolved element models to decide what a type exposes. A
package the lock names but the cache cannot supply produces no resolution
error — the lock is satisfiable, so `dart pub get` reports success — and the
analyzer answers `Undefined name` at each use, so a run emitted a SMALLER
reflection capability set and exited 0. `generateReflection` now runs
`PubCacheIntegrity.preflight` (tom_build_base >= 2.14.0) before anything reads
a dependency's sources, the summary stage included, and stops with the report:
which package, which version, and the remedy. Both the v2 executor and the
legacy CLI fail the run on it. `--show-cache-status` is not gated.

## 1.6.0

### Added — `-n` previews what a generation would write (scf11)

The tool declared `dryRun: false` because nothing read `args.dryRun`, so
tom_build_base refused `-n` (and before 2.12.0 it regenerated for real). A dry
run now runs the whole pipeline, compares each output with what is on disk the
way `--check` does, and lists `Would create` / `Would update` per file, ending
`[DRY RUN] ... Nothing was written.` Unlike `--check`, a difference is not a
failure: a preview answers "what would this do", it is not a verdict. `--check`
wins when both are given. The analyzer summary cache under `.dart_tool/` is
still maintained; no project file is touched.

## 1.5.0

### Changed — `-n` / `--dry-run` is now refused rather than silently ignored

The generator does not implement a dry-run mode: nothing in it reads
`args.dryRun`, so `-n` used to be accepted and the `*.reflection.dart` files
were written anyway, while the help advertised the flag.

tom_build_base 2.12.0 makes the `NavigationFeatures.dryRun` declaration
load-bearing, so `-n` now exits non-zero without writing, and the help no
longer offers it.

Requires tom_build_base >=2.12.0.

## 1.4.0

- **The generated header names this generator.** Every emitted
  `*.reflection.dart` opened with `// This file has been generated by the
  reflection package.` followed by `https://github.com/dart-lang/reflection` —
  a package that does not exist and a repository that does not either, both
  inherited from the `reflectable` lineage this fork derives from. It is the
  first line of every artifact, which made it the most-reproduced wrong name in
  the workspace: 124 committed files carried it, and a reader who followed it
  searched pub.dev for `reflection` and found something unrelated.

  The header is now the standard generated-code marker `tom_reflector` already
  emits, followed by this package's name and its real repository:

  ```text
  // GENERATED CODE - DO NOT MODIFY BY HAND
  // Generated by tom_reflection_generator.
  // https://github.com/al-the-bear/tom_reflection
  ```

  Consumers see the change on their next `build_runner` run; nothing but the
  comment differs, so a regenerated file is otherwise byte-identical.

  Pinned by three tests in `private_const_default_test.dart`, asserted against
  the *emitted text* rather than the emitter's source, so a refactor that moves
  where the header is assembled cannot satisfy them by accident.

- **New: `--check` verifies that committed `*.reflection.dart` files still
  match their sources.** The generator runs exactly as usual and then compares
  what it would emit against what is on disk, instead of overwriting it; it
  exits non-zero naming every file that differs or is missing, and modifies
  nothing.

  This closes a gap in which a reflected signature change left its generated
  counterpart stale and *nothing noticed*. Widening a parameter from `String?`
  to `Object?` in two packages changed a type index in each generated seed;
  neither was regenerated, and both were committed stale. Measured at the time:
  `dart analyze` was clean and both suites fully green, with identical test
  counts before and after regeneration — the stale part is metadata the tests
  never exercise. "Remember to regenerate" was the only thing standing in the
  way of a committed mismatch, and a habit is not a control.

  Available on the CLI, in nested/buildkit mode (a stale file fails the item),
  and through each project's `reflection_generation.sh --check`. A check costs a
  full generation run (~20–30 s per package) because answering the question
  means actually generating. See `doc/reflection_generator.md` § Check Mode.

## 1.3.2

- **Fix: a type annotation no longer carries the originating library's import
  prefix into the generated file.** Type annotations in constant expressions
  were emitted by prepending the generated prefix to the annotation's *source
  text*. For an annotation written through an import prefix — `lib.Imported`,
  or a type argument such as `List<lib.Imported>` — the source prefix came
  along, producing `prefixNN.lib.Imported`: the name `lib` is not in scope in
  the generated library, so it fails to compile with "The name 'lib' is being
  referenced through the prefix 'prefixNN', but it isn't defined in any of the
  libraries imported using that prefix". The helper now rebuilds the annotation
  from its parts (prefix + simple name + type arguments, the latter re-qualified
  recursively) instead of reusing source text. See
  `src/reflection_generator/constant_extractor.dart`.
- `dynamic` and `void` used as type arguments (e.g. `<String, dynamic>{}`) no
  longer raise a spurious `constant.type_annotation.unsupported` severe
  diagnostic. They belong to no library, take no prefix, and were already
  emitted correctly — only the diagnostic was wrong.
- **Test: the 1.3.1 type-literal fix is now covered.** A new end-to-end suite
  (`test/default_value_prefix_test.dart`) runs the real generator over a fixture
  whose optional parameters put a type literal in every position it can occupy —
  bare, map key, map value, list element, set element, nested collection, and
  behind a source import prefix — asserts the generated prefix in each, and
  resolves the emitted library with `dart analyze` so an unqualified name in any
  *other* position fails the suite too.

## 1.3.1

- **Fix: type-literal annotation arguments are now import-prefixed.** A bare
  type name used as a constant annotation argument — e.g. the `EmailService`
  in `@TomComponent(EmailService)` — is parsed as a `TypeLiteral`, an
  expression kind the constant extractor did not handle. It fell through to
  `Expression.toSource()` and was emitted UNQUALIFIED (`EmailService`), which
  is an undefined name in the generated `.reflection.dart` library and fails
  to compile (`Error: Undefined name 'EmailService'`). The extractor now
  routes `TypeLiteral` through the type-annotation helper, so it carries the
  correct import prefix (`prefixNN.EmailService`) and the owning library is
  registered for import. See
  `src/reflection_generator/constant_extractor.dart` (RCL1).

## 1.3.0

- **Deterministic output.** Import prefixes (`prefix0`, `prefix1`, …) are now
  numbered by a stable sort of the import URIs instead of the order libraries
  happened to be encountered while walking the element model. The same set of
  imported libraries therefore always yields byte-identical generated code,
  regardless of analyzer/SDK traversal order — eliminating spurious
  cross-machine diffs in `.reflection.dart` outputs. See
  `src/reflection_generator/prefix_renumber.dart`.
- **Build-runner-style progress.** `generateReflection` now prints a start
  banner (`Generating reflection for N target file(s)...`), a per-file
  `[i/N]` progress line for multi-file runs, and a timed completion summary
  (`Reflection generation succeeded after Xs — N generated, M skipped.`) in
  non-verbose mode, so a run is observable when nested under buildkit (where
  this tool's stdout is the only signal the user sees).
- Raised the `tom_analyzer_shared` floor to `>=0.6.1` for the verbose
  per-summary cache-usage trace (`using {pkg}@{ver}.sum from cache at {path}`),
  which lets a generation run be audited for actual cache reads.

## 1.2.1

- Track our latest published components: `tom_analyzer_shared` floor raised to
  `>=0.6.0` (ToolCacheLocator shared tool-cache root). All in-workspace
  dependencies now use lower-bound-only constraints (no upper cap) so
  `pub upgrade` resolves to our latest versions during active development.

## 1.2.0

- **Analyzer 10 migration**: widened the `analyzer` constraint from `^8.0.0`
  to `^10.0.0` and bumped `tom_analyzer_shared` to `^0.4.0` (analyzer-10 build).
  The generator's `package:analyzer/src/dart/constant/*` and element/type
  imports resolve unchanged on analyzer 10.
- The 20 `Element.isSynthetic` call sites (deprecated in analyzer 10 in favour
  of the `isOriginX` flag family) are now routed through a single
  `_elementIsSynthetic` helper. This preserves exact behaviour — including the
  local `MixinApplication` shim's `isSynthetic` override (which is relied upon
  at real call sites and would route through `noSuchMethod` if migrated to
  `isOriginDeclaration`) — and confines the deprecation suppression to one
  documented place. `isOriginDeclaration` is not a drop-in replacement because
  it is not declared on the base `Element` type.
- No behavioural change; supersedes the out-of-band `1.1.2` (identical source).

## 1.1.1

- **Bug fix**: Fixed incorrect prefix assignment for mixin-variant types
  in `NonGenericClassMirrorImpl` generation. When a type is a synthetic
  mixin application (e.g. `TomFormStringField with TomGenericFieldDecorationMixin`),
  the generic type parameter now uses the prefix for the *superclass*'s
  library rather than the synthetic `MixinApplication`'s library. Previously
  this caused `'SomeType' isn't a type` compile errors after regeneration.

## 1.1.0

- **Standalone CLI**: Added analyzer summary caching for 26x faster generation
  (38s vs 1269s on a Flutter project with 75 dependencies)
- Summary cache stored in `.tom/analyzer-cache/` with per-package versioned `.sum` files
- SDK summary self-generation with Flutter embedder support
- Topological dependency ordering for correct cross-package type resolution
- Fixed default parameter value extraction from summary-backed elements
- Fixed metadata annotation extraction from summary-backed elements
- CLI output now matches build_runner output byte-for-byte

## 1.0.2

- Bug fixes and internal improvements

## 1.0.1

- Repository reorganization: Moved to tom_module_reflection repository
- Changed tom_reflection dependency to pub.dev version

## 1.0.0

- Extracted the reflection builder/CLI from `tom_build` and `tom_build_tools`.
- Added reusable CLI runner (`runReflectionGeneratorCli`).
- Published documentation and tests within the new package.
