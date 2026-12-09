// Copyright (c) 2026, the Tom Framework authors. All rights reserved. Use of
// this source code is governed by a BSD-style license that can be found in
// the LICENSE file.

part of 'generator_implementation.dart';

/// What a program's seed knows of one package's reflection segment: the
/// manifest beside it, read.
class SegmentLink {
  /// The package the segment belongs to.
  final String packageName;

  /// The package's root directory.
  final String packageRoot;

  /// Whether the package comes from the pub cache: a stale segment of it
  /// cannot be regenerated, and is left out instead.
  final bool hosted;

  /// The classes the segment holds, by reflector identity
  /// (`<library URI>#<Class>`), each class as `<library URI>#<name>`.
  final Map<String, Set<String>> classesByReflector;

  /// The hash of each reflector's capabilities when the segment was written.
  final Map<String, String> capabilitiesHashByReflector;

  /// The foreign declarations the segment depends on, with their hashes.
  final Map<String, String> foreignDeclarations;

  /// Set once the segment was reported stale in check mode: it is still
  /// linked (as the generation run would, after regenerating it), and not
  /// reported again.
  bool acceptedStale = false;

  SegmentLink({
    required this.packageName,
    required this.packageRoot,
    required this.hosted,
    required this.classesByReflector,
    required this.capabilitiesHashByReflector,
    required this.foreignDeclarations,
  });

  /// Reads a manifest ([GeneratedSegment.manifest]).
  factory SegmentLink.fromManifest(
    String manifestYaml, {
    required String packageName,
    required String packageRoot,
    required bool hosted,
  }) {
    var yaml = loadYaml(manifestYaml) as YamlMap;
    var classes = <String, Set<String>>{};
    var capabilities = <String, String>{};
    for (Object? entry in (yaml['reflectors'] as YamlList?) ?? const []) {
      var reflector = entry as YamlMap;
      String identity = reflector['reflector'] as String;
      classes[identity] = {
        for (Object? name in (reflector['classes'] as YamlList?) ?? const [])
          name as String,
      };
      capabilities[identity] = reflector['capabilitiesHash'] as String;
    }
    var foreign = yaml['foreignDeclarations'] as YamlMap?;
    return SegmentLink(
      packageName: packageName,
      packageRoot: packageRoot,
      hosted: hosted,
      classesByReflector: classes,
      capabilitiesHashByReflector: capabilities,
      foreignDeclarations: {
        for (MapEntry<dynamic, dynamic> entry in (foreign ?? YamlMap()).entries)
          entry.key as String: entry.value as String,
      },
    );
  }

  /// The URI the seed imports the segment library by.
  String get importUri =>
      'package:$packageName/src/$packageName.reflection_segment.dart';
}

/// A seed built by linking ([GeneratorImplementation.buildLinkedMirrorLibrary]):
/// its source, or the segments found stale against the program.
class LinkedSeed {
  /// The seed library; null when [stale] is not empty or nothing was linked.
  final String? source;

  /// The segments whose fingerprint does not match the program, with the
  /// reason.
  final Map<SegmentLink, String> stale;

  /// True when no linked segment holds a class of the program's reflectors:
  /// the caller generates the whole program instead.
  final bool nothingLinked;

  const LinkedSeed._(this.source, this.stale, this.nothingLinked);
}

/// The classes of one reflector a seed emits: those no linked segment holds.
class _LinkScope implements _EmissionScope {
  /// The classes the linked segments hold for the reflector.
  final Set<String> segmentClasses;

  /// The packages whose linked segments have data for the reflector.
  final Set<String> segmentPackages;

  _LinkScope(this.segmentClasses, this.segmentPackages);

  @override
  bool owns(InterfaceElement element) =>
      !segmentClasses.contains(_elementIdentity(element));

  @override
  bool ownsLibrary(LibraryElement library) {
    Uri uri = library.uri;
    return !(uri.scheme == 'package' &&
        uri.pathSegments.isNotEmpty &&
        segmentPackages.contains(uri.pathSegments.first));
  }

  @override
  String? get fakeTypeSuffix => null;
}

/// The links of [links] whose fingerprint does not match [world], with the
/// reason: a reflector's capabilities, or a foreign declaration the segment
/// depends on, changed. Declarations of libraries the program does not reach
/// cannot be compared, and are not held against the segment.
Map<SegmentLink, String> _staleAgainstWorld(
  _ReflectionWorld world,
  List<SegmentLink> links,
) {
  var domains = {
    for (_ReflectorDomain domain in world.reflectors)
      _elementIdentity(domain._reflector): domain,
  };
  var libraries = {
    for (LibraryElement library in world.libraries)
      library.uri.toString(): library,
  };
  var stale = <SegmentLink, String>{};
  for (SegmentLink link in links) {
    if (link.acceptedStale) continue;
    String? reason;
    for (MapEntry<String, String> entry
        in link.capabilitiesHashByReflector.entries) {
      _ReflectorDomain? domain = domains[entry.key];
      if (domain == null) continue;
      String now = _sha256(
        domain._capabilities._capabilities.map(_describeCapability).join('\n'),
      );
      if (now != entry.value) {
        reason = 'the capabilities of ${entry.key} changed';
        break;
      }
    }
    if (reason == null) {
      for (MapEntry<String, String> entry in link.foreignDeclarations.entries) {
        var (found, hash) = _foreignDeclarationHash(entry.key, libraries);
        if (!found) continue;
        if (hash != entry.value) {
          reason = '${entry.key} changed';
          break;
        }
      }
    }
    if (reason != null) stale[link] = reason;
  }
  return stale;
}

/// The hash of the foreign declaration [key] (`<kind> <library URI>#<name>`,
/// as [_foreignDeclarations] writes it) as it is now: `(false, null)` when
/// the program does not reach its library, `(true, null)` when the library
/// no longer declares it.
(bool, String?) _foreignDeclarationHash(
  String key,
  Map<String, LibraryElement> libraries,
) {
  int space = key.indexOf(' ');
  int hashMark = key.lastIndexOf('#');
  if (space < 0 || hashMark < space) return (true, null);
  String kind = key.substring(0, space);
  String libraryUri = key.substring(space + 1, hashMark);
  String name = key.substring(hashMark + 1);
  LibraryElement? library = libraries[libraryUri];
  if (library == null) return (false, null);
  int dot = name.indexOf('.');
  String outer = dot < 0 ? name : name.substring(0, dot);
  String? inner = dot < 0 ? null : name.substring(dot + 1);
  InterfaceElement? interfaceNamed(String className) {
    for (InterfaceElement element in [
      ...library.classes,
      ...library.mixins,
      ...library.enums,
    ]) {
      if (element.name == className) return element;
    }
    return null;
  }

  switch (kind) {
    case 'mixin':
      InterfaceElement? mixin = interfaceNamed(name);
      return (true, mixin == null ? null : _sha256(_mixinSignature(mixin)));
    case 'constructor':
      InterfaceElement? owner = interfaceNamed(outer);
      for (ConstructorElement constructor in owner?.constructors ?? const []) {
        String constructorName = constructor.name ?? '';
        if (constructorName == 'new') constructorName = '';
        if (constructorName == (inner ?? '')) {
          return (true, _sha256(_declarationSignature(constructor)));
        }
      }
      return (true, null);
    default: // constant
      if (inner == null) {
        for (TopLevelVariableElement variable in library.topLevelVariables) {
          if (variable.name == name) {
            return (true, _sha256(_declarationSignature(variable)));
          }
        }
        return (true, null);
      }
      InterfaceElement? owner = interfaceNamed(outer);
      for (FieldElement field in owner?.fields ?? const []) {
        if (field.name == inner) {
          return (true, _sha256(_declarationSignature(field)));
        }
      }
      return (true, null);
  }
}
