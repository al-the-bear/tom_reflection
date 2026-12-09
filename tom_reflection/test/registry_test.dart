// Copyright (c) 2026, the Tom Framework authors. All rights reserved. Use of
// this source code is governed by a BSD-style license that can be found in
// the LICENSE file.

/// The registry of reflection data, without generated code: initialization,
/// whole-program assignment, segments and their member-symbol shares, and a
/// reference to a class no segment holds.
///
/// Mirrors over real classes, several segments and their composition are
/// tested in tom_reflection_test (`segments_test.dart`), which has generated
/// data to compare with.
library;

import 'package:test/test.dart';
import 'package:tom_reflection/generated.dart' as r;
import 'package:tom_reflection/tom_reflection.dart';

class First extends Reflection {
  const First() : super(typeCapability);
}

class Second extends Reflection {
  const Second() : super(typeCapability);
}

r.ReflectorData emptyData({List<Type> externalTypes = const []}) =>
    r.ReflectorData(
      <TypeMirror>[],
      null,
      null,
      <Type>[],
      0,
      {},
      {},
      null,
      null,
      externalTypes: externalTypes,
    );

void main() {
  // Must run first: the registry is uninitialized only until a test sets it.
  test('reading before initialization throws the initialization message', () {
    expect(
      () => r.data,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('initializeReflection()'),
        ),
      ),
    );
    expect(() => r.memberSymbolMap, throwsA(isA<StateError>()));
    expect(() => const First().canReflectType(int), throwsStateError);
  });

  test('a registered segment makes its reflector known', () {
    r.data = {};
    expect(Reflection.getInstance(First), isNull);
    r.registerReflectionData({const First(): emptyData()}, segment: 'one');
    expect(Reflection.getInstance(First), same(const First()));
    expect(Reflection.getInstance(Second), isNull);
    expect(r.data.keys, [const First()]);
    expect(r.data[const First()]!.segmentName, 'one');
  });

  test('assigning data replaces every segment', () {
    r.registerReflectionData({const First(): emptyData()}, segment: 'one');
    r.registerReflectionData({const Second(): emptyData()}, segment: 'two');
    r.data = {const Second(): emptyData()};
    expect(Reflection.getInstance(First), isNull);
    expect(Reflection.getInstance(Second), same(const Second()));
    expect(r.data[const Second()]!.segmentName, 'data');
  });

  test('member-symbol shares are merged', () {
    r.data = {};
    r.memberSymbolMap = null;
    r.registerReflectionData(
      {const First(): emptyData()},
      memberSymbolMap: {#a: 'a'},
      segment: 'one',
    );
    r.registerReflectionData(
      {const Second(): emptyData()},
      memberSymbolMap: {#b: 'b'},
      segment: 'two',
    );
    expect(r.memberSymbolMap, {#a: 'a', #b: 'b'});
  });

  test('a reference to a class no segment holds names the segment', () {
    r.data = {};
    r.ReflectorData segment = emptyData(externalTypes: [int]);
    r.registerReflectionData({const First(): segment}, segment: 'refers');
    expect(segment.isExternalTypeIndex(0), isTrue);
    expect(
      () => segment.typeMirrorAt(0),
      throwsA(
        isA<NoSuchCapabilityError>().having(
          (e) => '$e',
          'message',
          allOf(contains('`refers`'), contains('int')),
        ),
      ),
    );
  });

  group('one segment looked at and replaced', () {
    late r.ReflectorData one;
    late r.ReflectorData two;
    late r.ReflectorData three;

    setUp(() {
      r.data = {};
      one = emptyData();
      two = emptyData();
      three = emptyData();
      r.registerReflectionData({const First(): one}, segment: 'one');
      r.registerReflectionData({const First(): two}, segment: 'two');
      r.registerReflectionData({const First(): three}, segment: 'three');
      r.registerReflectionData({const Second(): emptyData()}, segment: 'x');
    });

    test('reflectionDataOf answers the segments in registration order', () {
      expect(r.reflectionDataOf(const First()), {
        'one': same(one),
        'two': same(two),
        'three': same(three),
      });
      expect(r.reflectionDataOf(const First()).keys, ['one', 'two', 'three']);
      expect(r.reflectionDataOf(const Second()).keys, ['x']);
      expect(
        () => (r.reflectionDataOf(const First()) as Map)['four'] = one,
        throwsUnsupportedError,
      );
    });

    test('data assigned whole is the one segment `data`', () {
      r.data = {const First(): emptyData()};
      expect(r.reflectionDataOf(const First()).keys, ['data']);
    });

    test('a replacement takes the place and the name of its segment', () {
      r.ReflectorData replacement = emptyData();
      r.replaceReflectionData(const First(), 'two', replacement);
      expect(r.reflectionDataOf(const First()), {
        'one': same(one),
        'two': same(replacement),
        'three': same(three),
      });
      expect(replacement.segmentName, 'two');
      expect(r.reflectionDataOf(const Second()).keys, ['x']);
    });

    test('an unknown segment is refused, naming the registered ones', () {
      expect(
        () => r.replaceReflectionData(const First(), 'four', emptyData()),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('`four`'), contains('one, two, three')),
          ),
        ),
      );
    });
  });
}
