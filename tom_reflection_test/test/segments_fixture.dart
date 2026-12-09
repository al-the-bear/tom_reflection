// Copyright (c) 2026, the Tom Framework authors. All rights reserved. Use of
// this source code is governed by a BSD-style license that can be found in
// the LICENSE file.

/// The classes of `segments_lib.dart` as reflection-data segments, written by
/// hand in the form a segment takes (`registerReflectionData`): each holds
/// only its own classes, with indices local to it, and refers to a class of
/// another segment by its `Type` (`externalTypes`).
///
/// This is a test fixture, not generator output: the generator does not emit
/// segments yet. Its entries are those of the generated whole-program data
/// (`segments_test.reflection.dart`), split and renumbered:
///
/// * [segmentOne] — `Box<T>` and `A` (and `T`);
/// * [segmentTwo] — `B`, whose superclass `A` is in [segmentOne];
/// * [segmentThree] — `C`, whose superclass `B` is in [segmentTwo] and whose
///   field `Box<B> box` names a class of [segmentOne] with a type argument of
///   [segmentTwo];
/// * [otherSegment] — `D`, under the other reflector;
/// * [shapeSegmentP], [shapeSegmentQ] — `P` and `Q extends P`, under a
///   reflector that checks argument lists against shape tables.
///
/// Each function builds fresh data, so a test registers mirrors no earlier
/// test has used.
library test_reflection.test.segments_fixture;

import 'package:tom_reflection/generated.dart' as r;
import 'package:tom_reflection/src/reflection/mirrors.dart' as m;
import 'package:tom_reflection/tom_reflection.dart' as r show Reflection;
import 'package:tom_reflection/tom_reflection.dart' show typeCapability;

import 'segments_lib.dart' as prefix0;

Map<r.Reflection, r.ReflectorData> segmentOne() => {
  const prefix0.SegmentReflector(): r.ReflectorData(
    <m.TypeMirror>[
      r.GenericClassMirrorImpl<prefix0.Box>(
        r'Box',
        r'test_reflection.test.segments_lib.Box',
        134217735,
        0,
        const prefix0.SegmentReflector(),
        const <int>[0],
        const <int>[4, 5, 6, 7, 8, 2, 3],
        const <int>[],
        -1,
        {},
        {},
        {},
        -1,
        0,
        const <int>[],
        null,
        null,
        (o) {
          return o is prefix0.Box;
        },
        const <int>[2],
        0,
      ),
      r.NonGenericClassMirrorImpl<prefix0.A>(
        r'A',
        r'test_reflection.test.segments_lib.A',
        134217735,
        1,
        const prefix0.SegmentReflector(),
        const <int>[1, 9, 10],
        const <int>[4, 5, 6, 7, 8, 9, 10, 11, 12],
        const <int>[],
        -1,
        {},
        {},
        {},
        -1,
        1,
        const <int>[],
        null,
        null,
      ),
      r.TypeVariableMirrorImpl(
        r'T',
        r'test_reflection.test.segments_lib.Box.T',
        const prefix0.SegmentReflector(),
        -1,
        0,
        null,
      ),
    ],
    <m.DeclarationMirror>[
      r.VariableMirrorImpl(
        r'content',
        67108869,
        0,
        const prefix0.SegmentReflector(),
        -1,
        -1,
        -1,
        const <int>[],
        null,
      ),
      r.VariableMirrorImpl(
        r'a',
        134348805,
        1,
        const prefix0.SegmentReflector(),
        -1,
        2,
        2,
        const <int>[],
        null,
      ),
      r.ImplicitGetterMirrorImpl(const prefix0.SegmentReflector(), 0, 2),
      r.ImplicitSetterMirrorImpl(const prefix0.SegmentReflector(), 0, 3),
      _method(r'==', 2097154, -1, 3, const <int>[1]),
      _method(r'toString', 2097154, -1, 4, const <int>[]),
      _method(r'noSuchMethod', 524290, -1, -1, const <int>[2]),
      _method(r'hashCode', 2097155, -1, 2, const <int>[]),
      _method(r'runtimeType', 2097155, -1, 5, const <int>[]),
      _method(r'greet', 2097154, 1, 4, const <int>[]),
      _method(r'who', 2097154, 1, 4, const <int>[]),
      r.ImplicitGetterMirrorImpl(const prefix0.SegmentReflector(), 1, 11),
      r.ImplicitSetterMirrorImpl(const prefix0.SegmentReflector(), 1, 12),
    ],
    <m.ParameterMirror>[
      _parameter(r'value', 67108870, 3, -1, -1),
      _parameter(r'other', 134348806, 4, 6, 6),
      _parameter(r'invocation', 134348806, 6, 7, 7),
      _parameter(r'value', 134348806, 12, 2, 2),
    ],
    <Type>[prefix0.Box, prefix0.A, int, bool, String, Type, Object, Invocation],
    2,
    {
      r'==': (dynamic instance) =>
          (x) => instance == x,
      r'toString': (dynamic instance) => instance.toString,
      r'noSuchMethod': (dynamic instance) => instance.noSuchMethod,
      r'hashCode': (dynamic instance) => instance.hashCode,
      r'runtimeType': (dynamic instance) => instance.runtimeType,
      r'content': (dynamic instance) => instance.content,
      r'greet': (dynamic instance) => instance.greet,
      r'who': (dynamic instance) => instance.who,
      r'a': (dynamic instance) => instance.a,
    },
    {
      r'content=': (dynamic instance, value) => instance.content = value,
      r'a=': (dynamic instance, value) => instance.a = value,
    },
    null,
    [],
  ),
};

/// `B`. Type index 1 is `A`, the first of [r.ReflectorData.externalTypes].
Map<r.Reflection, r.ReflectorData> segmentTwo() => {
  const prefix0.SegmentReflector(): r.ReflectorData(
    <m.TypeMirror>[
      r.NonGenericClassMirrorImpl<prefix0.B>(
        r'B',
        r'test_reflection.test.segments_lib.B',
        134217735,
        0,
        const prefix0.SegmentReflector(),
        const <int>[0, 1],
        const <int>[0, 1],
        const <int>[],
        1,
        {},
        {},
        {},
        -1,
        0,
        const <int>[],
        null,
        null,
      ),
    ],
    <m.DeclarationMirror>[
      _method(r'who', 2097154, 0, 1, const <int>[]),
      _method(r'twice', 2097154, 0, 2, const <int>[0]),
    ],
    <m.ParameterMirror>[_parameter(r'n', 134348806, 1, 2, 2)],
    <Type>[prefix0.B, String, int],
    1,
    {
      r'who': (dynamic instance) => instance.who,
      r'twice': (dynamic instance) => instance.twice,
    },
    {},
    null,
    [],
    externalTypes: <Type>[prefix0.A],
  ),
};

/// `C`. Type index 1 is `B`, 2 is `Box` ([r.ReflectorData.externalTypes]);
/// `types` holds `Box<B>`, `Box` and `B` for the field's reflected type, its
/// dynamic reflected type and its type argument.
Map<r.Reflection, r.ReflectorData> segmentThree() => {
  const prefix0.SegmentReflector(): r.ReflectorData(
    <m.TypeMirror>[
      r.NonGenericClassMirrorImpl<prefix0.C>(
        r'C',
        r'test_reflection.test.segments_lib.C',
        134217735,
        0,
        const prefix0.SegmentReflector(),
        const <int>[0, 1],
        const <int>[1, 2, 3],
        const <int>[],
        1,
        {},
        {},
        {},
        -1,
        0,
        const <int>[],
        null,
        null,
      ),
    ],
    <m.DeclarationMirror>[
      r.VariableMirrorImpl(
        r'box',
        151126021,
        0,
        const prefix0.SegmentReflector(),
        2,
        1,
        2,
        const <int>[3],
        null,
      ),
      _method(r'own', 2097154, 0, 4, const <int>[]),
      r.ImplicitGetterMirrorImpl(const prefix0.SegmentReflector(), 0, 2),
      r.ImplicitSetterMirrorImpl(const prefix0.SegmentReflector(), 0, 3),
    ],
    <m.ParameterMirror>[
      r.ParameterMirrorImpl(
        r'value',
        151126022,
        3,
        const prefix0.SegmentReflector(),
        2,
        1,
        2,
        const <int>[3],
        null,
        null,
        null,
      ),
    ],
    <Type>[
      prefix0.C,
      const m.TypeValue<prefix0.Box<prefix0.B>>().type,
      prefix0.Box,
      prefix0.B,
      String,
    ],
    1,
    {
      r'own': (dynamic instance) => instance.own,
      r'box': (dynamic instance) => instance.box,
    },
    {r'box=': (dynamic instance, value) => instance.box = value},
    null,
    [],
    externalTypes: <Type>[prefix0.B, prefix0.Box],
  ),
};

/// `D`, under the other reflector, as the generated whole-program data has it.
Map<r.Reflection, r.ReflectorData> otherSegment() => {
  const prefix0.OtherReflector(): r.ReflectorData(
    <m.TypeMirror>[
      r.NonGenericClassMirrorImpl<prefix0.D>(
        r'D',
        r'test_reflection.test.segments_lib.D',
        134217735,
        0,
        const prefix0.OtherReflector(),
        const <int>[-1],
        null,
        null,
        -1,
        {},
        {},
        {},
        -1,
        -1,
        const <int>[-1],
        null,
        {
          r'==': 1,
          r'toString': 0,
          r'noSuchMethod': 1,
          r'hashCode': 0,
          r'runtimeType': 0,
          r'name': 0,
        },
      ),
    ],
    null,
    null,
    <Type>[prefix0.D],
    1,
    {
      r'==': (dynamic instance) =>
          (x) => instance == x,
      r'toString': (dynamic instance) => instance.toString,
      r'noSuchMethod': (dynamic instance) => instance.noSuchMethod,
      r'hashCode': (dynamic instance) => instance.hashCode,
      r'runtimeType': (dynamic instance) => instance.runtimeType,
      r'name': (dynamic instance) => instance.name,
    },
    {},
    null,
    [
      const [0, 0, null],
      const [1, 0, null],
    ],
  ),
};

/// `P`, under [prefix0.ShapeReflector], which checks argument lists against
/// shape tables (it has no declarations capability).
Map<r.Reflection, r.ReflectorData> shapeSegmentP() => {
  const prefix0.ShapeReflector(): r.ReflectorData(
    <m.TypeMirror>[
      r.NonGenericClassMirrorImpl<prefix0.P>(
        r'P',
        r'test_reflection.test.segments_lib.P',
        134217735,
        0,
        const prefix0.ShapeReflector(),
        const <int>[-1],
        null,
        null,
        -1,
        {},
        {},
        {},
        -1,
        0,
        const <int>[],
        null,
        {
          r'==': 1,
          r'toString': 2,
          r'noSuchMethod': 1,
          r'hashCode': 2,
          r'runtimeType': 2,
          r'add': 0,
        },
      ),
    ],
    null,
    null,
    <Type>[prefix0.P],
    1,
    {
      r'==': (dynamic instance) =>
          (x) => instance == x,
      r'toString': (dynamic instance) => instance.toString,
      r'noSuchMethod': (dynamic instance) => instance.noSuchMethod,
      r'hashCode': (dynamic instance) => instance.hashCode,
      r'runtimeType': (dynamic instance) => instance.runtimeType,
      r'add': (dynamic instance) => instance.add,
    },
    {},
    null,
    [
      const [2, 0, null],
      const [1, 0, null],
      const [0, 0, null],
    ],
  ),
};

/// `Q extends P`: its shape table holds its own `q` only; `add` and the
/// members of `Object` are in [shapeSegmentP]'s. Type index 1 is `P`.
Map<r.Reflection, r.ReflectorData> shapeSegmentQ() => {
  const prefix0.ShapeReflector(): r.ReflectorData(
    <m.TypeMirror>[
      r.NonGenericClassMirrorImpl<prefix0.Q>(
        r'Q',
        r'test_reflection.test.segments_lib.Q',
        134217735,
        0,
        const prefix0.ShapeReflector(),
        const <int>[-1],
        null,
        null,
        1,
        {},
        {},
        {},
        -1,
        0,
        const <int>[],
        null,
        {r'q': 0},
      ),
    ],
    null,
    null,
    <Type>[prefix0.Q],
    1,
    {r'q': (dynamic instance) => instance.q},
    {},
    null,
    [
      const [0, 0, null],
    ],
    externalTypes: <Type>[prefix0.P],
  ),
};

/// A segment of [MixinReflector] holding one class named by the `FakeType`
/// a mixin application gets: two such segments name theirs alike.
Map<r.Reflection, r.ReflectorData> mixinSegment(String simpleName) => {
  const MixinReflector(): r.ReflectorData(
    <m.TypeMirror>[
      r.NonGenericClassMirrorImpl<Object>(
        simpleName,
        'test_reflection.test.segments_fixture.$simpleName',
        134217735,
        0,
        const MixinReflector(),
        const <int>[-1],
        null,
        null,
        -1,
        {},
        {},
        {},
        -1,
        -1,
        const <int>[-1],
        null,
        null,
      ),
    ],
    null,
    null,
    <Type>[mixinApplicationType],
    1,
    {},
    {},
    null,
    null,
  ),
};

/// The `FakeType` both [mixinSegment]s name their class with.
const mixinApplicationType = r.FakeType(
  'test_reflection.test.segments_fixture.Base with Mixed',
);

class MixinReflector extends r.Reflection {
  const MixinReflector() : super(typeCapability);
}

r.MethodMirrorImpl _method(
  String name,
  int descriptor,
  int owner,
  int reflectedReturnType,
  List<int> parameters,
) => r.MethodMirrorImpl(
  name,
  descriptor,
  owner,
  -1,
  reflectedReturnType,
  reflectedReturnType,
  const <int>[],
  parameters,
  const prefix0.SegmentReflector(),
  null,
);

r.ParameterMirrorImpl _parameter(
  String name,
  int descriptor,
  int owner,
  int reflectedType,
  int dynamicReflectedType,
) => r.ParameterMirrorImpl(
  name,
  descriptor,
  owner,
  const prefix0.SegmentReflector(),
  -1,
  reflectedType,
  dynamicReflectedType,
  const <int>[],
  null,
  null,
  null,
);
