# Reflection Generator Implementation

How `tom_reflection_generator` produces its output: the pipeline, the classes
that carry it, the three kinds of output (a whole program, a linked seed, a
package's segment), and what makes a run fast. Usage is in
[reflection_generator.md](reflection_generator.md), the options in
[reflectiongenerator_user_reference.md](reflectiongenerator_user_reference.md).

## Architecture

```text
lib/src/generation/
└── reflection_generation.dart    # the pipeline: targets, summary stage, resolver,
                                  # per-target generation, segments, the link session
lib/src/reflection_generator/
├── generator_implementation.dart # GeneratorImplementation: reflector discovery,
│                                 # capabilities, world computation, output assembly
├── reflection_world.dart         # the reflected world: reflectors and their classes
├── reflector_domain.dart         # one reflector's classes and their mirror code
├── domain_classes.dart           # per-class mirror data
├── utility_classes.dart          # enumerators, the class set (segment mode, placeholders)
├── segment.dart                  # segment emission and its manifest
├── link.dart                     # linking a seed against segments
├── capabilities.dart             # capability evaluation
├── metadata_extractor.dart       # metadata of reflected elements
├── constant_extractor.dart       # default values and other constants
├── import_collector.dart         # the generated file's imports
├── prefix_renumber.dart          # deterministic import prefixes
├── code_layout.dart              # the output's line breaks and indentation
├── library_resolver.dart         # LibraryResolver, FileId
├── standalone_resolver.dart      # the CLI's resolver (analysis context, summaries)
├── build_runner_resolver.dart    # the build_runner resolver
└── ...                           # encodings, diagnostics, mixin applications, descriptors
```

## The pipeline

`generateReflection(projectRoot:, targets:, options:)` runs one project:

1. **Targets.** The configured entry points (positional arguments, else
   `generate_for` of the `tom_reflection_generator:` section of `buildkit.yaml`,
   else the builder's `generate_for` in `build.yaml`, the fallback for a
   package without that section), and the package's segment when it opts in
   (`reflection_segment: true`).
2. **Summary cache stage** (`tom_analyzer_shared`). Dependencies are loaded from
   analyzer summaries: `hosted` and `sdk` ones by version, `path` ones by a hash
   of their `pubspec.yaml` and `lib/` sources. Missing summaries are built and
   cached under `.tom/analyzer-cache/`.
3. **Resolver.** A `StandaloneLibraryResolver` over one analysis context with
   those summaries, for the whole run.
4. **Per entry point** (`processReflectionFile`): the entry library is resolved,
   the libraries it reaches are collected, and the file is generated. With
   linking (the default), a `SegmentLinkSession` finds the segments of the
   packages it reaches and the file is linked against them
   (`buildLinkedMirrorLibrary`); without any usable segment, or with
   `--no-link`, it is the whole program (`buildMirrorLibrary`).
5. **The segment** (`processReflectionSegment`): the package's own libraries
   are generated as its segment with a manifest (`buildSegmentLibrary`).
6. **Layout, then write or check.** The generator lays out the output itself
   (`code_layout.dart`, `layoutGeneratedCode`): every bracket group that does
   not fit in 80 columns is broken, only whitespace between tokens is added,
   no formatter runs. Then it is written, or with `--check` compared with the
   committed file; a difference is reported `STALE`, naming the file.

## Classes

### GeneratorImplementation

```dart
GeneratorImplementation({
  String reflectionPackageName = 'tom_reflection',
  bool useAllCapabilities = false,
});

/// A whole program: every class the program's reflectors cover.
Future<String> buildMirrorLibrary(resolver, inputId, generatedLibraryId,
    inputLibrary, visibleLibraries, suppressedWarnings);

/// A seed linked against [links]: only the classes no linked segment holds.
Future<LinkedSeed> buildLinkedMirrorLibrary(resolver, inputId,
    generatedLibraryId, inputLibrary, visibleLibraries, links, seedName,
    suppressedWarnings);

/// A package's segment: the classes declared in the package.
Future<GeneratedSegment> buildSegmentLibrary(resolver, packageName,
    generatedLibraryId, packageLibraries, visibleLibraries,
    fingerprintInputs, suppressedWarnings);
```

The generator always lays out its output itself (`code_layout.dart`).

Each computes the reflected world (`_computeWorld`): the reflector classes
(subclasses of `Reflection`) and the classes annotated with them, the
capabilities of each reflector (from its constructor's source, or from a
constant instance when the reflector's library comes from a summary), and the
closure of covered classes under the reflector's quantifiers
(`superclassQuantifyCapability`, `typeAnnotationQuantifyCapability`, ...). The
emitter then writes one `ReflectorData` per reflector.

### LibraryResolver and StandaloneLibraryResolver

`LibraryResolver` is the generator's view of the analyzer: `resolveFile`,
`libraryFor`, `fileIdForElement`, `astNodeFor`, `isImportable` and the visible
`libraries`. `StandaloneLibraryResolver` implements it for the CLI and keeps
each resolved library for the run, so a library is resolved once however many
of its elements are mirrored. `BuildRunnerLibraryResolver` implements it for the
build_runner builder the package also ships (not recommended: no segments, no
linking, no `--check`).

### SegmentLinkSession, SegmentLink, GeneratedSegment

`SegmentLinkSession` serves the entry points of one run: it reads the manifest
of every package in the program's closure that has one (`SegmentLink`), checks
it — without analysis (format, generator version, sources hash, runtime version
of a `path` package) and against the program (each reflector's capabilities, the
foreign declarations the segment depends on) — regenerates a stale segment of a
`path` package in place, and leaves out a stale one from the pub cache with a
warning. `GeneratedSegment` is a segment library with its manifest.

## Output format

**A whole program** (no segments):

```dart
// GENERATED CODE - DO NOT MODIFY BY HAND
import 'dart:core';
import 'package:my_app/src/model.dart' as prefix1;
// ...
final _data = <r.Reflection, r.ReflectorData>{
  const prefix0.MyReflector(): r.ReflectorData(<m.TypeMirror>[...], ...),
};
final _memberSymbolMap = ...;

void initializeReflection() {
  r.data = _data;
  r.memberSymbolMap = _memberSymbolMap;
}
```

Inside a `ReflectorData` mirrors refer to each other by index: the first
`supportedClassCount` type mirrors are the classes, `types` lists their `Type`s
and after them the reflected types members name (instantiations such as
`List<String>`, function types).

**A linked seed** imports each segment it links against and registers its own
data first, then the segments (`annotatedClasses` lists classes in registration
order, so discovery that walks it finds the program's own classes first):

```dart
import 'package:tom_core_kernel/src/tom_core_kernel.reflection_segment.dart'
    as segment0;
// ...
void initializeReflection() {
  r.data = <r.Reflection, r.ReflectorData>{};
  r.memberSymbolMap = null;
  r.registerReflectionData(_data,
      memberSymbolMap: _memberSymbolMap, segment: 'my_app:bin/main.dart');
  r.registerReflectionData(segment0.reflectionSegment,
      memberSymbolMap: segment0.reflectionSegmentMemberSymbols,
      segment: segment0.reflectionSegmentName);
}
```

**A segment** (`lib/src/<package>.reflection_segment.dart`) exports
`reflectionSegment`, `reflectionSegmentMemberSymbols` and
`reflectionSegmentName`, and never initializes reflection. A class of another
segment is named by its `Type` in `ReflectorData.externalTypes`: a type-mirror
index at or beyond `typeMirrors.length` refers to `externalTypes[i -
typeMirrors.length]`, resolved across the reflector's registered segments. A
member's reflected type of such a class is written into `types` as a reflected
type of its own. A class's member list stops at its first covered superclass in
another segment; the runtime composes the rest by name. The manifest beside it
(`.manifest.yaml`) records the fingerprint: format version, generator and
runtime versions, a hash of the package's sources, the foreign declarations the
segment depends on (mixins, constants), and per reflector its identity,
capabilities hash, classes and foreign types.

The emitter works on placeholder indices for classes of other segments
(2^40 and up) and renumbers them once the segment's own type mirrors are
counted. Import prefixes are renumbered by import URI, so the output does not
depend on the order the analyzer delivered libraries in.

## Error handling

The generator reports what it cannot render through `package:logging`; the run
counts them and ends with `N SEVERE diagnostic(s) in M distinct case(s) — the
generated mirror is incomplete` (`doc/reflection_generator.md` § Diagnostics
lists the cases). A failure to resolve a target is a hard failure and fails the
run. Warnings a project can suppress (`WarningKind`): `badSuperclass`,
`badNamePattern`, `badMetadata`, `badReflectorClass`, `unsupportedType`,
`unusedReflector`.

## Performance

- **Each library is resolved once per run** (`StandaloneLibraryResolver`); the
  per-element lookups that used to dominate a run are map reads.
- **Dependencies come from analyzer summaries**, `path` dependencies included
  (keyed by content), so only the entry point's own package is analyzed from
  source.
- **Segments**: a package's classes are generated once into its segment, and a
  program's seed holds only what no segment holds, so a seed is a fraction of
  the whole program and a change in a package regenerates its segment only.
- **No formatter.** The generator lays out its output in one linear pass.
- `--timings` prints where a run's time went, per phase and per origin of the
  mirrored elements (own package, other `path` package, `hosted`, SDK). Its
  phase mechanics are tom_analyzer_shared's `PhaseTimings`
  (`package:tom_analyzer_shared/phase_timings.dart`), shared with
  tom_d4rt_generator; `lib/src/timing/generation_timings.dart` adds the
  phases, the origins and their tables.

## Testing

The generator's suite (`test/`) covers, among others:

| Test | What |
| ---- | ---- |
| `reflection_generation_test.dart`, `reflection_check_test.dart` | generation and `--check` of entry points |
| `segment_generation_test.dart` | a segment: its classes, foreign types, manifest, determinism, `--check`; registered segments answer as the whole program does |
| `link_step_test.dart` | linking over a chain and a diamond of fixture packages: stale `path` and hosted segments, whole-program reflectors, `--check` |
| `segment_only_test.dart` | `--segment-only` through the command line |
| `path_dependency_edit_test.dart`, `summary_reflector_test.dart` | summaries of `path` dependencies; a reflector read from a summary |
| `resolution_memo_test.dart`, `generation_timings_test.dart` | one resolution per library; `--timings` |
| `code_layout_test.dart`, `output_layout_test.dart` | the layout: line breaks only between tokens, strings and comments untouched; seeds and segments laid out, parsing, analyzing, running, byte-identical across runs |
| `cli_documented_commands_test.dart` | the documented command lines through the package's bin; an unmatched target fails |
| `mixin_application_test.dart` | mixin applications (`S with M`, and chained) mirrored without a SEVERE diagnostic: every `MixinApplication` member the generator asks for is implemented |
| `record_function_type_arguments_test.dart` | closed record and function type arguments written out without SEVERE; open ones (naming a type parameter) still SEVERE |
| `summary_source_determinism_test.dart` | a seed (linked and whole-program) is byte-identical whether the dependencies' summaries were built in the run, read from the cache, or not used (`--no-cache`) |
| `prefix_renumber_test.dart`, `version_stamp_test.dart`, `file_id_test.dart`, ... | the smaller pieces |

`tom_reflection_test` holds the end-to-end fixture suite against the runtime.

## See Also

- [Reflection Generator Usage](reflection_generator.md)
- [CLI reference](reflectiongenerator_user_reference.md)
- [Analyzer summary caching](analyzer_summary_integration.md)
- [Tom Reflection Package](../../tom_reflection/README.md)
