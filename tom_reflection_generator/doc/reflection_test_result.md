# Tom Reflection Test Results

The state of `tom_reflection_test`, the end-to-end suite of engine 1: the
fixtures ported from the original `google/reflectable.dart` repository plus the
Tom additions, each a test file with its committed `*.reflection.dart`.

## Summary

Measured on 2026-12-09 with `tom_reflection` 1.2.0 and
`tom_reflection_generator` 1.13.3:

| Metric | Value |
| ------ | ----- |
| Test files | 73 |
| Tests (`dart test`) | 306, all passing |
| Committed seeds up to date (`dart run tom_reflection_generator --check`) | 73 of 73 |

Run the suite with `testkit :test` (or `dart test`) in `tom_reflection_test`,
and check the committed seeds with `dart run tom_reflection_generator --check`.

## What the suite covers

The capability and language surface of the runtime and the generator: invoking
(instance, static, constructors with default and optional arguments),
declarations, type relations, metadata, reflected types (generic, nested,
`void`, dynamic), quantifiers (superclass, subtype, global, type annotations),
mixins and mixin applications, enums, libraries, name clashes and import
prefixes, meta reflectors (reflecting on the reflectors themselves), and
reflection data in several segments of one program (`segments_test.dart`:
segments registered in any order and after first use, inherited members
composed across segments, duplicates, one segment's data looked at and replaced
through `reflectionDataOf` / `replaceReflectionData`).

## Adaptations from the original repository

1. **Package imports**: `package:reflectable` → `package:tom_reflection/tom_reflection.dart`.
2. **Library names**: `test_reflectable.test.*` → `test_reflection.test.*`.
3. **GlobalQuantifyCapability patterns** name `tom_reflection.Reflection`.

`operator_test.dart` of the original repository is not part of the suite: the
file does not exist there.
