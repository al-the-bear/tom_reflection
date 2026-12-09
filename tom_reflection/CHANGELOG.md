# Changelog

## 1.1.0

### Added — reflection data in several segments per program

`registerReflectionData(segmentData, memberSymbolMap: …, segment: …)` (in
`generated.dart`) registers one segment: per reflector the `ReflectorData` of
the classes it holds and its share of the member-symbol map. A reflector's data
is the list of its segments, each with its own indices; mirrors are bound to
the segment they belong to. A segment refers to a class of another by `Type`
(`ReflectorData.externalTypes`, `typeMirrorAt`), resolved across the
reflector's segments on first use; registering after first use is supported.
`instanceMembers` are composed across segments (overrides win), argument lists
of inherited members are checked by the declaring class, and `reflectType`,
`canReflect`, `annotatedClasses`, `libraries` and `Reflection.getInstance` see
every segment. A class registered twice is an error naming it and both
segments with assertions enabled; otherwise the first registration wins.
Mixin applications (`FakeType`) stay inside their segment.

Assigning `data` (what every generated `initializeReflection()` does) works
unchanged: it installs one segment per reflector, and a program of one
generated file behaves exactly as before. `data` and `memberSymbolMap` are now
getter/setter pairs; reading them before initialization throws the same
`StateError` as before.

## 1.0.2

No code changes; `lib/` is identical to 1.0.1. Packaging and licensing only:

- Add a NOTICE file carrying the BSD 3-Clause attribution for the
  `reflectable` package this package is derived from.
- Correct the copyright holder's name in LICENSE.
- Correct the repository URL (`tom_module_reflection` → `tom_reflection`).
- Rewrite the README to the standard module structure; update the example.

## 1.0.1

- Repository reorganization: Moved to tom_module_reflection repository
- Updated repository URL

## 1.0.0

- Initial version.
