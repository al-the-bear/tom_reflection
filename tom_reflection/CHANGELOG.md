# Changelog

## 1.2.1

### Fixed — the type mirror of a generic-typed field or parameter (reflection rtgen1)

For a field or parameter whose type is a generic class (`Box<B> box`),
`declaration.type` answered an instantiated generic class mirror whose
`reflectedType` was `Type` (the runtime type of the `Type` object passed in),
and `hasReflectedType` was true also without `reflectedTypeCapability`, its
reflected type then being `Null`. The variable's type now takes the declared
type itself: `reflectedType` is `Box<B>` (for `Box<B>?` the variable's reflected
type), and without `reflectedTypeCapability` `hasReflectedType` is false.
`reflectedTypeArguments` and `originalDeclaration` are unchanged.
`GenericClassMirrorImpl.createInstantiatedGenericClassMirror`, which takes an
instance, is unchanged; the variable path no longer goes through it.

## 1.2.0

### Added — one segment's data, looked at and replaced

`reflectionDataOf(reflector)` (in `generated.dart`) answers the reflection data
registered for a reflector, one entry per segment by the name it was registered
under, in registration order (`data` for data assigned whole).
`replaceReflectionData(reflector, segment, replacement)` puts a replacement in
a segment's place and under its name, binds the replacement's mirrors to it and
drops what was composed across the reflector's segments. For tests that patch
generated data (a class's mirror, a field's annotations, a setter): with
segments, `data` answers only each reflector's first segment, and assigning it
replaces every segment, so neither can patch the segment that holds a class.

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
