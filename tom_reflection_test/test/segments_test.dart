// Copyright (c) 2026, the Tom Framework authors. All rights reserved. Use of
// this source code is governed by a BSD-style license that can be found in
// the LICENSE file.

/// Reflection data registered as several segments
/// (`registerReflectionData`), against the same classes as one program.
///
/// The reference is the generated whole-program data
/// (`segments_test.reflection.dart`, installed by `initializeReflection()`);
/// the segments are `segments_fixture.dart`: `Box` and `A`, then `B`, then
/// `C`, and `D` under a second reflector. Each test starts from an empty
/// registry (`r.data = {}`).
library test_reflection.test.segments_test;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_reflection/generated.dart' as r;
import 'package:tom_reflection/tom_reflection.dart';

import 'segments_fixture.dart';
import 'segments_lib.dart';
import 'segments_test.reflection.dart';

/// What the whole-program data answers, recorded before the segment tests.
late Map<String, Set<String>> referenceInstanceMembers;
late Map<String, String> referenceDeclaringClassOfWho;

void registerAllSegments() {
  r.registerReflectionData(segmentOne(), segment: 'one');
  r.registerReflectionData(segmentTwo(), segment: 'two');
  r.registerReflectionData(segmentThree(), segment: 'three');
  r.registerReflectionData(otherSegment(), segment: 'other');
}

ClassMirror classOf(Type type) =>
    segmentReflector.reflectType(type) as ClassMirror;

void main() {
  setUpAll(() {
    initializeReflection();
    referenceInstanceMembers = {
      for (Type type in [A, B, C])
        '$type': classOf(type).instanceMembers.keys.toSet(),
    };
    referenceDeclaringClassOfWho = {
      for (Type type in [A, B, C])
        '$type': classOf(type).instanceMembers['who']!.owner.simpleName,
    };
  });

  setUp(() {
    r.data = <Reflection, r.ReflectorData>{};
  });

  group('a whole program assigned to data', () {
    test('reflects on every class, as before', () {
      initializeReflection();
      expect(segmentReflector.canReflect(C()), isTrue);
      expect(otherReflector.canReflect(D()), isTrue);
      expect(segmentReflector.reflect(C()).invoke('twice', [4]), 8);
      expect(classOf(C).superclass, classOf(B));
    });

    test('replaces every registered segment', () {
      registerAllSegments();
      r.data = <Reflection, r.ReflectorData>{};
      expect(Reflection.getInstance(SegmentReflector), isNull);
      expect(segmentReflector.canReflect(C()), isFalse);
    });
  });

  group('three segments of one reflector', () {
    setUp(registerAllSegments);

    test('superclasses resolve across segments, by Type', () {
      expect(classOf(C).superclass, same(classOf(B)));
      expect(classOf(B).superclass, same(classOf(A)));
      expect(classOf(C).isSubclassOf(classOf(A)), isTrue);
    });

    test('instanceMembers are those of the whole program', () {
      for (Type type in [A, B, C]) {
        expect(
          classOf(type).instanceMembers.keys.toSet(),
          referenceInstanceMembers['$type'],
          reason: '$type',
        );
      }
    });

    test('an override wins over the inherited member', () {
      for (Type type in [A, B, C]) {
        expect(
          classOf(type).instanceMembers['who']!.owner.simpleName,
          referenceDeclaringClassOfWho['$type'],
          reason: '$type',
        );
      }
      expect(classOf(C).instanceMembers['greet']!.owner, same(classOf(A)));
    });

    test('inherited members are invoked through the instance mirror', () {
      InstanceMirror c = segmentReflector.reflect(C());
      expect(c.invoke('greet', []), 'hello from A');
      expect(c.invoke('who', []), 'B');
      expect(c.invoke('twice', [21]), 42);
      expect(c.invoke('own', []), 'C');
      c.invokeSetter('a', 7);
      expect(c.invokeGetter('a'), 7);
      // The argument list does not fit `twice`, declared in another segment.
      expect(
        () => c.invoke('twice', []),
        throwsA(isA<NoSuchCapabilityError>()),
      );
    });

    test('each member resolves its indices in its own segment', () {
      MethodMirror twice = classOf(C).instanceMembers['twice']!;
      expect(twice.parameters.single.simpleName, 'n');
      expect(twice.parameters.single.reflectedType, int);
      expect(twice.reflectedReturnType, int);
      expect(classOf(A).declarations['a']!.simpleName, 'a');
      expect(
        (classOf(A).declarations['a'] as VariableMirror).reflectedType,
        int,
      );
    });

    test('a type argument from another segment', () {
      var box = classOf(C).declarations['box'] as VariableMirror;
      expect(box.reflectedType, Box<B>().runtimeType);
      var boxType = box.type as ClassMirror;
      expect(boxType.originalDeclaration, same(classOf(Box)));
      expect(boxType.reflectedTypeArguments, [B]);
      expect(boxType.typeArguments.single, same(classOf(B)));
    });

    test('reflectType, canReflect and instances of generic classes', () {
      expect(segmentReflector.canReflectType(B), isTrue);
      expect(segmentReflector.canReflect(B()), isTrue);
      expect(segmentReflector.canReflect(D()), isFalse);
      ClassMirror ofInstance = segmentReflector.reflect(Box<A>()).type;
      expect(ofInstance.originalDeclaration, same(classOf(Box)));
      expect(segmentReflector.reflect(C()).type, same(classOf(C)));
    });

    test('annotatedClasses covers every segment', () {
      expect(
        segmentReflector.annotatedClasses.map((c) => c.simpleName).toSet(),
        {'Box', 'A', 'B', 'C'},
      );
    });
  });

  group('a reflector checking argument lists against shape tables', () {
    setUp(() {
      r.registerReflectionData(shapeSegmentP(), segment: 'p');
      r.registerReflectionData(shapeSegmentQ(), segment: 'q');
    });

    test('a method inherited from another segment is checked there', () {
      InstanceMirror q = shapeReflector.reflect(Q());
      expect(q.invoke('q', []), 'Q');
      expect(q.invoke('add', [1, 2]), 3);
      expect(q.invoke('toString', []), isA<String>());
      expect(() => q.invoke('add', [1]), throwsA(isA<NoSuchCapabilityError>()));
      expect(() => q.invoke('q', [1]), throwsA(isA<NoSuchCapabilityError>()));
    });
  });

  group('two reflectors in different segments', () {
    setUp(registerAllSegments);

    test('both are reflectors, each with its own classes', () {
      // `getInstance` reads the reflectors of every registered segment.
      expect(Reflection.getInstance(SegmentReflector), same(segmentReflector));
      expect(Reflection.getInstance(OtherReflector), same(otherReflector));
      expect(otherReflector.reflect(D()).invoke('name', []), 'D');
      expect(otherReflector.canReflect(C()), isFalse);
      expect(segmentReflector.canReflectType(D), isFalse);
    });
  });

  group('one segment looked at and replaced', () {
    setUp(registerAllSegments);

    /// A copy of [data] whose lists and maps can be patched.
    r.ReflectorData copyOf(r.ReflectorData data) => r.ReflectorData(
      List.of(data.typeMirrors),
      data.memberMirrors == null ? null : List.of(data.memberMirrors!),
      data.parameterMirrors,
      data.types,
      data.supportedClassCount,
      Map.of(data.getters),
      Map.of(data.setters),
      data.libraryMirrors,
      data.parameterListShapes,
      externalTypes: data.externalTypes,
    );

    test('reflectionDataOf names the segments in registration order', () {
      expect(r.reflectionDataOf(segmentReflector).keys, [
        'one',
        'two',
        'three',
      ]);
      expect(r.reflectionDataOf(otherReflector).keys, ['other']);
    });

    test('data assigned whole is the one segment `data`', () {
      initializeReflection();
      expect(r.reflectionDataOf(segmentReflector).keys, ['data']);
    });

    test('a patched copy takes its segment\'s place', () {
      // Looked up first, so the replacement has to drop what was composed.
      expect(segmentReflector.reflect(B()).invoke('twice', [4]), 8);
      final copy = copyOf(r.reflectionDataOf(segmentReflector)['two']!)
        ..getters['twice'] = (dynamic instance) =>
            (int n) => -n;

      r.replaceReflectionData(segmentReflector, 'two', copy);

      expect(r.reflectionDataOf(segmentReflector).keys, [
        'one',
        'two',
        'three',
      ]);
      expect(r.reflectionDataOf(segmentReflector)['two'], same(copy));
      expect(segmentReflector.reflect(B()).invoke('twice', [4]), -4);
      // The copy still resolves across the segments, both ways.
      expect(classOf(C).superclass, same(classOf(B)));
      expect(classOf(B).superclass, same(classOf(A)));
      expect(classOf(B).instanceMembers.keys.toSet(), {
        ...referenceInstanceMembers['B']!,
      });
    });

    test('an unknown segment is refused, naming the registered ones', () {
      expect(
        () => r.replaceReflectionData(
          segmentReflector,
          'nine',
          copyOf(r.reflectionDataOf(segmentReflector)['one']!),
        ),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('one, two, three'),
          ),
        ),
      );
    });
  });

  group('registration order and registration after first use', () {
    test('a segment registered after reflection was used', () {
      r.registerReflectionData(segmentOne(), segment: 'one');
      r.registerReflectionData(segmentTwo(), segment: 'two');
      expect(segmentReflector.canReflectType(C), isFalse);
      expect(classOf(B).instanceMembers.keys, contains('greet'));

      r.registerReflectionData(segmentThree(), segment: 'three');
      expect(segmentReflector.canReflectType(C), isTrue);
      expect(classOf(C).superclass, same(classOf(B)));
      expect(segmentReflector.reflect(C()).invoke('greet', []), 'hello from A');
    });

    test('a subclass registered before its superclass', () {
      r.registerReflectionData(segmentTwo(), segment: 'two');
      ClassMirror b = classOf(B);
      // `A` is not registered yet: B has its own members only.
      expect(b.instanceMembers.keys.toSet(), {'who', 'twice'});
      expect(() => b.superclass, throwsA(isA<NoSuchCapabilityError>()));

      r.registerReflectionData(segmentOne(), segment: 'one');
      expect(b.superclass, same(classOf(A)));
      expect(b.instanceMembers.keys.toSet(), referenceInstanceMembers['B']);
      expect(b.instanceMembers['who']!.owner, same(b));
    });
  });

  group('the same class twice', () {
    test('is an error naming the class and both segments (asserts on)', () {
      r.registerReflectionData(segmentOne(), segment: 'one');
      expect(
        () => r.registerReflectionData(segmentOne(), segment: 'one again'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('Box'), contains('`one`'), contains('`one again`')),
          ),
        ),
      );
    });

    test('the first registration wins without asserts', () async {
      // `dart run` runs without assertions, as a release build does.
      ProcessResult run = await Process.run(Platform.resolvedExecutable, [
        'run',
        'test/segments_duplicate_check.dart',
      ]);
      expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
      expect('${run.stdout}', contains('first segment wins'));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('mixin applications of two segments do not clash', () {
      r.registerReflectionData(mixinSegment('First'), segment: 'x');
      r.registerReflectionData(mixinSegment('Second'), segment: 'y');
      const reflector = MixinReflector();
      expect(reflector.annotatedClasses.map((c) => c.simpleName).toList(), [
        'First',
        'Second',
      ]);
      expect(reflector.reflectType(mixinApplicationType).simpleName, 'First');
    });
  });
}
