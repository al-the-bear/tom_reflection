// Copyright (c) 2026, the Tom Framework authors. All rights reserved. Use of
// this source code is governed by a BSD-style license that can be found in
// the LICENSE file.

part of 'generator_implementation.dart';

/// The version of the manifest format ([GeneratedSegment.manifest]); raised
/// only when a reader of the old format could misread the new one.
const int segmentManifestFormatVersion = 1;

/// A package's reflection segment as generated: the library and its
/// manifest.
class GeneratedSegment {
  /// The segment library: the package's reflection data, exported for
  /// `registerReflectionData`; it never initializes reflection itself.
  final String library;

  /// The sidecar manifest (YAML): the segment's fingerprint. It is not
  /// imported by anything, so it never reaches a binary.
  final String manifest;

  /// The reflectors that got no segment, with the reason.
  final Map<String, String> excludedReflectors;

  const GeneratedSegment(this.library, this.manifest, this.excludedReflectors);
}

/// The inputs of a segment's fingerprint that the generator does not see in
/// the analyzer's element model.
class SegmentFingerprintInputs {
  /// The SHA-256 (hex) of the package's contributing sources.
  final String sourcesHash;

  /// The version of `tom_reflection` the package resolves.
  final String runtimeVersion;

  /// The version of this generator.
  final String generatorVersion;

  const SegmentFingerprintInputs({
    required this.sourcesHash,
    required this.runtimeVersion,
    required this.generatorVersion,
  });
}

/// Which classes and libraries of a reflector's world are emitted, when not
/// all of them are: the rest is held by segments, and referred to by `Type`.
abstract class _EmissionScope {
  /// Whether [element] is emitted here.
  bool owns(InterfaceElement element);

  /// Whether [library] is emitted here (without a class of it being so).
  bool ownsLibrary(LibraryElement library);

  /// Appended to the description of a `FakeType` (a mixin application or a
  /// private class), or null.
  String? get fakeTypeSuffix;
}

/// The package a segment is generated for.
class _SegmentScope implements _EmissionScope {
  final String packageName;

  _SegmentScope(this.packageName);

  @override
  String get fakeTypeSuffix => '@$packageName';

  /// Whether [library] belongs to the package (`package:<name>/...`).
  @override
  bool ownsLibrary(LibraryElement library) {
    Uri uri = library.uri;
    return uri.scheme == 'package' &&
        uri.pathSegments.isNotEmpty &&
        uri.pathSegments.first == packageName;
  }

  /// Whether [element] belongs to the package. A mixin application belongs
  /// to the library of the class whose superclass it is.
  @override
  bool owns(InterfaceElement element) => ownsLibrary(element.library);
}

/// Why [domain]'s reflector gets no segment, or null when it gets one.
///
/// A segment holds what a reflector covers inside one package, decided from
/// that package alone. A reflector that covers classes because of something
/// elsewhere in the program cannot be decided per package.
String? _wholeProgramReason(
  _ReflectorDomain domain,
  Set<InterfaceElement> globallyQuantified,
) {
  if (globallyQuantified.contains(domain._reflector)) {
    return 'it is a GlobalQuantifyCapability / GlobalQuantifyMetaCapability '
        'reflector, which covers classes anywhere in the program';
  }
  if (domain._capabilities._impliesDownwardsClosure) {
    return 'it has subtypeQuantifyCapability, which covers every subtype in '
        'the program';
  }
  return null;
}

/// What a segment's manifest records about one of its reflectors.
class _SegmentReflectorRecord {
  final String identity;
  final String capabilitiesHash;
  final List<String> capabilities;
  final List<String> classes;
  final List<String> foreignTypes;

  _SegmentReflectorRecord(
    this.identity,
    this.capabilities,
    this.classes,
    this.foreignTypes,
  ) : capabilitiesHash = _sha256(capabilities.join('\n'));
}

/// The code of a segment's data and what its manifest records.
class _SegmentCode {
  final String code;
  final String memberSymbolMap;
  final List<_SegmentReflectorRecord> reflectors;
  final Map<String, String> excludedReflectors;
  final Map<String, String> foreignDeclarations;

  _SegmentCode(
    this.code,
    this.memberSymbolMap,
    this.reflectors,
    this.excludedReflectors,
    this.foreignDeclarations,
  );
}

/// Generates [segment]'s data for every reflector of [world] that covers a
/// class (or library) of the package and can have a segment.
Future<_SegmentCode> _generateSegmentCode(
  _ReflectionWorld world,
  _SegmentScope segment,
  List<WarningKind> suppressedWarnings,
) async {
  var typedefs = <FunctionType, int>{};
  var typedefsCode = '\n';
  var reflectorsCode = <String>[];
  var records = <_SegmentReflectorRecord>[];
  var excluded = <String, String>{};
  var included = <_ReflectorDomain>[];
  var ownClasses = <InterfaceElement>{};

  for (_ReflectorDomain reflector in world.reflectors) {
    String identity = _elementIdentity(reflector._reflector);
    String? reason = _wholeProgramReason(
      reflector,
      world.globallyQuantifiedReflectors,
    );
    if (reason != null) {
      excluded[identity] = reason;
      continue;
    }
    bool coversPackage =
        (await reflector.classes).any(segment.owns) ||
        reflector._libraries.items.any(segment.ownsLibrary);
    if (!coversPackage) continue;

    reflector._segment = segment;
    String reflectorCode = await reflector._generateCode(
      world,
      world.importCollector,
      typedefs,
      suppressedWarnings,
    );
    if (typedefs.isNotEmpty) {
      for (DartType dartType in typedefs.keys) {
        String body = await reflector._typeCodeOfTypeArgument(
          dartType,
          world.importCollector,
          <String>{},
          typedefs,
          suppressedWarnings,
          useNameOfGenericFunctionType: false,
          // The typedef names the type; a `?` goes where the name is used.
          includeNullabilitySuffix: false,
        );
        typedefsCode +=
            '\ntypedef ${_typedefName(typedefs[dartType]!)} = $body;';
      }
      typedefs.clear();
    }
    reflectorsCode.add(
      '${await reflector._constConstructionCode(world.importCollector)}: '
      '$reflectorCode',
    );
    included.add(reflector);

    _InterfaceElementEnhancedSet classes = await reflector.classes;
    ownClasses.addAll(classes);
    records.add(
      _SegmentReflectorRecord(
        identity,
        reflector._capabilities._capabilities.map(_describeCapability).toList(),
        (classes.map(_elementIdentity).toList()..sort()),
        (classes.externalElements.items.map(_elementIdentity).toSet().toList()
          ..sort()),
      ),
    );
  }

  String memberSymbolMap = 'null';
  if (included.any((domain) => domain._capabilities._impliesMemberSymbols)) {
    memberSymbolMap = _formatAsMap(
      (world.memberNames.toList()..sort()).map(
        (String name) => "const Symbol(r'$name'): r'$name'",
      ),
    );
  }

  return _SegmentCode(
    'final reflectionSegment = <r.Reflection, r.ReflectorData>'
    '${_formatAsMap(reflectorsCode)};$typedefsCode',
    memberSymbolMap,
    records,
    excluded,
    _foreignDeclarations(segment, ownClasses, world.importCollector),
  );
}

/// The declarations of other packages the segment's code depends on: the
/// mixins its classes apply, and the constants and constructors its default
/// values and metadata name. Each maps to a hash of what the segment relies
/// on, so a change to one changes the manifest.
Map<String, String> _foreignDeclarations(
  _SegmentScope segment,
  Set<InterfaceElement> ownClasses,
  _ImportCollector importCollector,
) {
  var result = <String, String>{};
  void addMixin(InterfaceElement mixin) {
    if (segment.owns(mixin)) return;
    result['mixin ${_elementIdentity(mixin)}'] = _sha256(
      _mixinSignature(mixin),
    );
  }

  for (InterfaceElement element in ownClasses) {
    if (element is MixinApplication) {
      addMixin(element.mixin);
    } else {
      for (InterfaceType mixin in element.mixins) {
        addMixin(mixin.element);
      }
    }
  }
  for (Element element in importCollector._referencedDeclarations) {
    LibraryElement? library = element.library;
    if (library == null || segment.ownsLibrary(library)) continue;
    String kind = element is ConstructorElement ? 'constructor' : 'constant';
    result['$kind ${_elementIdentity(element)}'] = _sha256(
      _declarationSignature(element),
    );
  }
  return result;
}

/// What the segment relies on of a mixin of another package: its members'
/// signatures.
String _mixinSignature(InterfaceElement mixin) {
  var lines = <String>[
    for (FieldElement field in mixin.fields)
      if (!_elementIsSynthetic(field)) 'field ${field.displayString()}',
    for (MethodElement method in mixin.methods)
      'method ${method.displayString()}',
    for (GetterElement getter in mixin.getters)
      if (!_elementIsSynthetic(getter)) 'getter ${getter.displayString()}',
    for (SetterElement setter in mixin.setters)
      if (!_elementIsSynthetic(setter)) 'setter ${setter.displayString()}',
  ]..sort();
  return lines.join('\n');
}

/// What the segment relies on of a constant or a constructor of another
/// package: its value or its signature, as declared.
///
/// The writer meets a declaration as the code uses it: the constructor of a
/// generic annotation class instantiated (`TomEndpoint<Object, Object>(...)`).
/// The link check ([_foreignDeclarationHash]) finds it in its class, as
/// declared (`TomEndpoint<requestType, resultType>(...)`). Both hash the
/// declaration ([Element.baseElement]), or a segment using another package's
/// generic class is stale in every program linking it.
String _declarationSignature(Element element) {
  element = element.baseElement;
  if (element is PropertyAccessorElement) {
    element = element.variable.baseElement;
  }
  if (element is VariableElement) {
    return '${element.displayString()} = '
        '${element.computeConstantValue()}';
  }
  return element.displayString();
}

/// `<library URI>#<name>` of a declaration; for a member,
/// `<library URI>#<Class>.<name>`.
String _elementIdentity(Element element) {
  if (element is MixinApplication) {
    // Synthetic: it has a library, but no enclosing element of its own.
    return '${element.library.uri}#${_qualifiedName(element)}';
  }
  String? libraryUri = element.library?.uri.toString();
  Element? enclosing = element.enclosingElement;
  String name = element.name ?? '';
  if (element is ConstructorElement && (name.isEmpty || name == 'new')) {
    name = '';
  }
  if (enclosing is InterfaceElement) {
    name = '${enclosing.name}${name.isEmpty ? '' : '.$name'}';
  }
  return '$libraryUri#$name';
}

/// A deterministic description of [capability] for the manifest.
String _describeCapability(ec.ReflectCapability capability) {
  if (capability is ec.NamePatternCapability) {
    return '${capability.runtimeType}(${capability.namePattern})';
  }
  if (capability is ec.MetadataQuantifiedCapability) {
    return '${capability.runtimeType}'
        '(${_elementIdentity(capability.metadataType)})';
  }
  if (capability is ec.SuperclassQuantifyCapability) {
    Element? upperBound = capability.upperBound;
    return 'SuperclassQuantifyCapability('
        '${upperBound == null ? 'null' : _elementIdentity(upperBound)}, '
        'excludeUpperBound: ${capability.excludeUpperBound})';
  }
  if (capability is ec.TypeAnnotationQuantifyCapability) {
    return 'TypeAnnotationQuantifyCapability'
        '(transitive: ${capability.transitive})';
  }
  return '${capability.runtimeType}';
}

String _sha256(String text) => sha256.convert(utf8.encode(text)).toString();

/// The manifest of a segment, as YAML, with every list sorted so that it is
/// the same on every host.
String _segmentManifest({
  required String packageName,
  required String segmentPath,
  required SegmentFingerprintInputs inputs,
  required _SegmentCode code,
}) {
  String quoted(String value) => "'${value.replaceAll("'", "''")}'";
  var out = StringBuffer()
    ..writeln('# GENERATED FILE - DO NOT MODIFY BY HAND')
    ..writeln('# The fingerprint of the reflection segment beside it, written')
    ..writeln('# by tom_reflection_generator. Not imported by any library.')
    ..writeln('formatVersion: $segmentManifestFormatVersion')
    ..writeln('package: ${quoted(packageName)}')
    ..writeln('segment: ${quoted(segmentPath)}')
    ..writeln('generatorVersion: ${quoted(inputs.generatorVersion)}')
    ..writeln('runtimeVersion: ${quoted(inputs.runtimeVersion)}')
    ..writeln('sourcesHash: ${quoted(inputs.sourcesHash)}');
  var foreign = code.foreignDeclarations.keys.toList()..sort();
  out.writeln(
    'foreignDeclarationsHash: ${quoted(_sha256([for (var key in foreign) '$key ${code.foreignDeclarations[key]}'].join('\n')))}',
  );
  if (foreign.isEmpty) {
    out.writeln('foreignDeclarations: {}');
  } else {
    out.writeln('foreignDeclarations:');
    for (String key in foreign) {
      out.writeln(
        '  ${quoted(key)}: ${quoted(code.foreignDeclarations[key]!)}',
      );
    }
  }
  var reflectors = [...code.reflectors]
    ..sort((a, b) => a.identity.compareTo(b.identity));
  if (reflectors.isEmpty) {
    out.writeln('reflectors: []');
  } else {
    out.writeln('reflectors:');
    for (_SegmentReflectorRecord reflector in reflectors) {
      out
        ..writeln('  - reflector: ${quoted(reflector.identity)}')
        ..writeln('    capabilitiesHash: ${quoted(reflector.capabilitiesHash)}')
        ..writeln('    capabilities:');
      for (String capability in reflector.capabilities) {
        out.writeln('      - ${quoted(capability)}');
      }
      void list(String key, List<String> values) {
        if (values.isEmpty) {
          out.writeln('    $key: []');
          return;
        }
        out.writeln('    $key:');
        for (String value in values) {
          out.writeln('      - ${quoted(value)}');
        }
      }

      list('classes', reflector.classes);
      list('foreignTypes', reflector.foreignTypes);
    }
  }
  var excluded = code.excludedReflectors.keys.toList()..sort();
  if (excluded.isEmpty) {
    out.writeln('excludedReflectors: {}');
  } else {
    out.writeln('excludedReflectors:');
    for (String key in excluded) {
      out.writeln('  ${quoted(key)}: ${quoted(code.excludedReflectors[key]!)}');
    }
  }
  return out.toString();
}
