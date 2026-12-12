# Changelog

## Unreleased

### Added — the [PERF] measurements are collected and compared (reflection sce58)

- `tool/perf_collect.dart` runs the performance tests (or reads a saved log)
  and writes their `[PERF]` lines to `testlog/perf_<YYYYMMDD-HHMM>[-<label>].csv`
  with the host, Dart version and commit; `tool/perf_compare.dart` compares
  two runs (the two newest by default), prints the ratio per op and names the
  ops that moved beyond a tolerance; `--fail-on-regression` exits 1 on a
  slower op. Tested in `test/tool/perf_records_test.dart`.

### Fixed — no machine path in generated code (reflection sce57)

- `ReflectionGenerator` imported a library outside `lib/` (an entry point
  under `test/`, `bin/` or `example/`) by its absolute `file:///` URI, so the
  generated code carried the generating machine's folders and differed from
  host to host (234473 characters on mbp, 234453 on bomber for the same
  fixture). Such a library is now imported by its path relative to the
  generated file (`ReflectionConfig.getOutputPath()`), with `/` on every
  platform; no workspace root is needed. `test/reflection/portable_output_test.dart`
  requires no absolute path in the output, the same bytes from two checkout
  locations, and the relative import to resolve.

### Added — the reflection repository's SCC45 resolution guard

- `test/scc45_resolution_guard_test.dart` walks every package under
  `tom_ai/reflection`, fixtures and samples included, and fails when a lock
  resolves a `tom_*` package behind a version already in the pub cache
  (F-SCC45-2), resolves a direct dependency from a path the pubspec does not
  declare (F-SCC45-1), or when an engine-1 sample declares a `tom_reflection` or
  `tom_reflection_generator` floor below the cached release (F-SCC45-4). Its
  exception and held-back lists are empty, and F-SCC45-3 / F-SCC45-5 fail an
  entry that no longer holds anything back. The repository's own copy of the
  d4rt repository's guard; `_bin/check_frozen_locks.py tom_ai/reflection` asks
  the same read-only.

### Changed — analyzer 14 and tom_analyzer_shared 0.15.0

- The package resolves `analyzer ^14.5.0` and `tom_analyzer_shared >=0.15.0`,
  the releases the reflection generator takes, so a program that reaches both
  engines resolves one analyzer. Class, enum and extension-type declarations
  are named through `namePart.typeName`; `AnalyzerContextBuilder.build` no
  longer takes `excludedPaths`, which analyzer 14's context collection dropped
  and no caller passed.
- An annotation is named as the source writes it. Analyzer 14 displays an
  unnamed constructor as `Entity.new`, so `@Entity()` read `Entity.new`, and
  everything matching annotations by name (the samples' `@Entity` lookups, the
  model's JSON round trip) stopped finding it. `@Entity.named()` stays
  `Entity.named`, a constant `@entity` stays `entity`.
- Both generators' headers ignore `deprecated_member_use` and
  `experimental_member_use` beside `type=lint`: a generated file mirrors the API
  it reflects, and analyzer 14 marks much of its own API experimental
  (`reflect_analyzer`'s output raised about 2,000 warnings).
- The build examples' snapshots and outputs are regenerated on analyzer 14.

### Fixed — `reflector --barrel` / `--entry` in a project without a `tom_reflector:` section

- The reflector skipped every project without a `tom_reflector:` section of
  `buildkit.yaml` and reported success, so `reflector --barrel lib/x.dart
  --output lib/x.r.dart` wrote nothing there. A project is skipped only when the
  command line names no input (`REF-EXE-5`).
- `--output` and `--entry` are taken relative to the project, as `--barrel` is;
  they were taken relative to the directory the tool started in, which is
  another folder during a scan.

### Fixed — regeneration does not reflect its own previous output

- The reflector analyzed every library of the package, so once
  `lib/main.r.dart` existed the next run described it too: the output imported
  itself and listed its own `reflectionApi`, a top-level inference cycle that
  does not compile. `TomAnalyzer.analyzeBarrel` takes `excludePaths`, and the
  reflector excludes the file it is about to write, so a run with and without
  the previous output gives the same file (`REF-IDEM-1`).

### Changed — `tool/` runs anywhere, and `doc/` holds only what a person wrote

- `analyze_uam_full`, `find_annotations` and `run_cross_reference` named a
  workspace that no longer exists (`Code/tom2`) and failed at their first entry
  point. They share `tool/uam_targets.dart` with `run_uam_reflection` now — one
  list of UAM entry points, derived from the workspace root the scripts find
  from their own location (`tool/workspace.dart`) — and each runs end to end.
- `extract_analyzer_element_api` looked for "the newest analyzer 8.x in the pub
  cache" and found none once the dependency moved to 10.x. It reads the
  analyzer this package resolves instead.
- Every tool writes its output under the workspace's untracked
  `ztmp/tom_reflector/<name>/`, never into `doc/`. The generated files `doc/`
  carried — the `doc/generated/` trees, three tabular dumps, the element-API
  extraction, and `tool/uam_full_analysis.txt` — are untracked, together with
  `doc/uam_analyzer.md`, a record of one run against the dead workspace.
- `tool/test_analyzer.dart` is removed: it analysed the barrel of the package's
  former name and had outlived its question.
- `doc/tom_analyzer_design.md` opens by stating that it is the original design
  record, where the code has diverged from it, and which documents describe the
  package as it is.

## 1.3.0

### Added — `-n` on reflector, analyzer and reflection_analyzer (scf11)

All three declared `dryRun: false` — nothing read `args.dryRun`, so
tom_build_base refused `-n`. They write files (the reflection output, the
analysis YAML/JSON), so a preview is meaningful: every write now goes through
`writeOrPreview`, which under `-n` prints `[DRY RUN] Would create` /
`Would update` for each output that would change and writes nothing. Analysis
printed to stdout is unaffected.

## 1.2.0

### Changed — `-n` / `--dry-run` is now refused rather than silently ignored

The analyzer, reflection-analyzer and reflector tools do not implement a
dry-run mode: nothing in the package reads `args.dryRun`, so `-n` used to be
accepted and the work done anyway, while the help advertised the flag.

tom_build_base 2.12.0 makes the `NavigationFeatures.dryRun` declaration
load-bearing, so `-n` now exits non-zero, and the help no longer offers it.

Requires tom_build_base >=2.12.0.

## 1.1.0

### Removed — `lib/src/ast/`, an unreachable copier that had stopped compiling (scd12_aicx)

`lib/src/ast/` held ~196 KB across `converter.dart`, `visitor.dart`,
`token.dart`, `serializable_ast.dart` and `nodes/node.dart`, all dated
2026-02-25. It duplicated what `tom_ast_generator` is documented to own: the
1:1 walk of the analyzer AST into the mirror `SAstNode` tree.

It was exported by no barrel, imported by nothing, and covered by no test —
and, measured rather than assumed, **it no longer compiled**. Analysed with
its `analysis_options.yaml` exclusion lifted it reports **855 errors**: 294
undefined named parameters, 288 missing required arguments, 143 undefined
identifiers, 12 unresolvable URIs. It was written against an earlier shape of
`tom_ast_model` and never updated; node types it constructs (`SScriptTag`,
`SConfiguration`, `SDottedName`, `SLibraryIdentifier`, `STypeAlias`) do not
exist in the `tom_ast_model` it declared a dependency on.

The `analyzer: exclude:` entry that hid this — annotated "AST module is
incomplete (WIP)" — is removed with it.

The subtree was the sole reason this package depended on `tom_ast_model`, so
that dependency is dropped too.

## 1.0.0

- Initial version.
