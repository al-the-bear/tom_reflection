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
}
