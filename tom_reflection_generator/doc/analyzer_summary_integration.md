# Analyzer Summary Cache

Before it analyzes a package, `reflectiongenerator` builds or reuses
**analyzer summaries** of the package's dependencies: binary bundles of their
analysed type information. The analyzer reads a dependency's types from its
summary instead of parsing and resolving its sources, so a run spends its time
on the package itself.

The cache is implemented in
[tom_analyzer_shared](https://pub.dev/packages/tom_analyzer_shared)
(`runSummaryCacheStage`, `SummaryCacheManager`, `DependencyResolver`,
`SummaryGenerator`), which the d4rt bridge generator uses too. Its
[user guide](https://github.com/al-the-bear/tom_basics/blob/main/tom_analyzer_shared/doc/analyzer_shared.md)
describes the cache in full; this page says what it means for the reflection
generator.

## What is cached

| Dependency | Cached | Keyed by |
| --- | --- | --- |
| The Dart SDK (`dart:` libraries) | yes | the SDK version |
| `hosted` packages (pub.dev, another pub server) | yes | the locked version |
| `sdk` packages (`flutter`, ...) | yes | the Flutter or Dart version |
| `path` packages | yes | a content key: a SHA-256 over the package's `pubspec.yaml` and every `.dart` file under its `lib/` |
| `git` packages | no | analysed from source |

A package summary's file name also carries a hash of its **dependency
closure** (every cacheable package it depends on, with its version or content
key). A changed dependency therefore gives every package depending on it a new
summary, and a summary is never read against a closure it was not linked
against. An edited path package gets a new content key, so the first run after
the edit reads it from its new sources.

A package without libraries under `lib/` needs no summary. A dependency whose
summary cannot be built is analysed from source: a missing summary costs time,
never correctness.

## Where it lives

```text
<tool cache>/analyzer-cache/<analyzer-major>/<dart-sdk>+d<data-version>/
    sdk@<dart-sdk>.sum
    <package>@<version>+<closure-hash>.sum
```

The tool cache is the first of:

1. the folder named by the `TOM_TOOL_CACHE` environment variable;
2. `.tom/` of the workspace root (the nearest folder above the package holding
   `buildkit_master.yaml`), so every package of a workspace shares one cache;
3. `.tom/` of the package itself.

Each toolchain (analyzer major, Dart SDK and the analyzer's data version) has a
partition of its own, so an SDK or analyzer update starts with an empty
partition instead of reading summaries it cannot use. A member of a Dart pub
workspace is resolved as its workspace root, so member and root share their
summaries.

## How the generator uses it

`generateReflection` (what `reflectiongenerator` and `buildkit
:reflectiongenerator` run) calls `runSummaryCacheStage` for the package first,
with its path dependencies included (`cachePathDependencies: true`). The stage
reads `pubspec.lock`, builds the summaries that are missing, and returns the
SDK summary and the package summaries; the generator passes them to
`StandaloneLibraryResolver` (`sdkSummaryPath`, `librarySummaryPaths`), which
analyzes the package against them. When the linker regenerates the stale
reflection segment of a path package, it runs the stage for that package's
root the same way.

A dependency read from a summary and one read from source give the same
generated code: `--no-cache`, a warm cache and `--rebuild-cache` produce
byte-identical output ([reflection_generator.md](reflection_generator.md),
*Reproducibility*). `--timings` shows the stage as its own phase.

## Options

| Option | Effect |
| --- | --- |
| `--no-cache` | Skip the stage: every dependency is analysed from source |
| `--rebuild-cache` | Delete the current partition's summaries, then build them again |
| `--show-cache-status` | Print the cache folder, its size and a `[CACHED]` / `[MISSING]` line per dependency, then stop without generating |
| `--cache-only=<package>` | Consider only the named package(s) (repeatable) |

In code they are the `ReflectionGenerationOptions` fields `noCache`,
`rebuildCache`, `showCacheStatus` and `cacheOnlyPackages`.

## Cleaning up

Nothing deletes cache files automatically. `analyzer_cache_gc` from
tom_analyzer_shared lists the partitions and removes those not used for a
given number of days (`analyzer_cache_gc list`,
`analyzer_cache_gc clean --older-than 90`); see the
[user guide](https://github.com/al-the-bear/tom_basics/blob/main/tom_analyzer_shared/doc/analyzer_shared.md#cleaning-up-analyzer_cache_gc).

## API

`package:tom_reflection_generator/summary.dart` re-exports tom_analyzer_shared,
so code that imports it gets `runSummaryCacheStage`, `SummaryCacheManager`,
`DependencyResolver`, `SummaryGenerator` and the rest of the cache's API from
there.
