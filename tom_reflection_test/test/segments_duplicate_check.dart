// Copyright (c) 2026, the Tom Framework authors. All rights reserved. Use of
// this source code is governed by a BSD-style license that can be found in
// the LICENSE file.

/// Run by `segments_test.dart` with `dart run`, which runs without
/// assertions as a release build does: a class registered by two segments is
/// then no error, and the first registration wins.
///
/// Prints `first segment wins` and exits 0 when it does, else exits 1.
library test_reflection.test.segments_duplicate_check;

import 'dart:io';

import 'package:tom_reflection/generated.dart' as r;
import 'package:tom_reflection/tom_reflection.dart' show Reflection;

import 'segments_fixture.dart';
import 'segments_lib.dart';

void main() {
  var assertionsOn = false;
  assert(assertionsOn = true);
  if (assertionsOn) {
    stderr.writeln('run me without --enable-asserts');
    exit(1);
  }
  Map<Reflection, r.ReflectorData> first = segmentOne();
  r.registerReflectionData(first, segment: 'first');
  r.registerReflectionData(segmentOne(), segment: 'second');
  var firstA = first.values.single.typeMirrors[1];
  if (identical(segmentReflector.reflectType(A), firstA) &&
      segmentReflector.reflect(A()).invoke('greet', []) == 'hello from A') {
    stdout.writeln('first segment wins');
    exit(0);
  }
  stderr.writeln('the second registration was taken');
  exit(1);
}
