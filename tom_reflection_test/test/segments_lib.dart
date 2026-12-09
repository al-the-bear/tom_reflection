// Copyright (c) 2026, the Tom Framework authors. All rights reserved. Use of
// this source code is governed by a BSD-style license that can be found in
// the LICENSE file.

/// The classes `segments_test.dart` reflects on: a hierarchy `A` <- `B` <- `C`
/// and a generic `Box<T>` under one reflector, `D` under another, and
/// `P` <- `Q` under a third that has no declarations capability.
///
/// `segments_test.reflection.dart` (generated) holds the data of all of them
/// as one program; `segments_fixture.dart` holds the same classes as segments:
/// `Box` and `A`, then `B`, then `C`, and `D` alone.
library test_reflection.test.segments_lib;

import 'package:tom_reflection/tom_reflection.dart';

class SegmentReflector extends Reflection {
  const SegmentReflector()
    : super(
        instanceInvokeCapability,
        declarationsCapability,
        typeRelationsCapability,
        typeCapability,
        reflectedTypeCapability,
      );
}

const segmentReflector = SegmentReflector();

class OtherReflector extends Reflection {
  const OtherReflector() : super(instanceInvokeCapability, typeCapability);
}

const otherReflector = OtherReflector();

/// Invokes and knows type relations, but not declarations: it checks an
/// argument list against the shape tables of the generated data.
class ShapeReflector extends Reflection {
  const ShapeReflector()
    : super(instanceInvokeCapability, typeRelationsCapability);
}

const shapeReflector = ShapeReflector();

@segmentReflector
class Box<T> {
  T? content;
}

@segmentReflector
class A {
  int a = 1;
  String greet() => 'hello from A';
  String who() => 'A';
}

@segmentReflector
class B extends A {
  @override
  String who() => 'B';
  int twice(int n) => 2 * n;
}

@segmentReflector
class C extends B {
  Box<B> box = Box<B>();
  String own() => 'C';
}

@otherReflector
class D {
  String name() => 'D';
}

@shapeReflector
class P {
  int add(int a, int b) => a + b;
}

@shapeReflector
class Q extends P {
  String q() => 'Q';
}
