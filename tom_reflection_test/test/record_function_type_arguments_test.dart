// Copyright (c) 2026. Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// Record and function types as reflected type arguments (reflection
// tcextensionb52): a closed one (no free type variable) is reflected like a
// class type, at any depth and with its nullability, named fields and
// `required` named parameters; an open one, which names a type parameter,
// gets no reflected type arguments, as a bare type parameter does.

library test_reflection.test.record_function_type_arguments_test;

import 'package:test/test.dart';
import 'package:tom_reflection/tom_reflection.dart';

import 'record_function_type_arguments_test.reflection.dart';

class Reflector extends Reflection {
  const Reflector()
    : super(
        reflectedTypeCapability,
        invokingCapability,
        typeRelationsCapability,
        declarationsCapability,
        typeCapability,
      );
}

const reflector = Reflector();

/// The type [T] as a value: a record or function type has no literal.
Type typeOf<T>() => T;

@reflector
class Box<X> {}

@reflector
class Pair<K, V> {}

@reflector
class Holder<T> {
  Box<(double, int)>? records;
  Box<(int,)>? oneField;
  Box<(int, {String name})>? namedField;
  Box<(double, int)?>? nullableRecords;
  Box<(int?, void Function()?)>? innerNullable;
  Box<void Function()>? callbacks;
  Box<int Function(String, {required bool flag})>? requiredNamed;
  Box<String Function([int])?>? nullableFunctions;
  Pair<String, Box<(int, void Function(String))>>? nested;
  Box<((int, String), void Function((double,)))>? nestedDirect;
  Box<(double, T)>? openRecord;
  Box<T Function()>? openFunction;
}

List<Type> reflectedTypeArgumentsOf(String field) {
  final holder = reflector.reflectType(Holder) as ClassMirror;
  final variable = holder.declarations[field] as VariableMirror;
  return (variable.type as ClassMirror).reflectedTypeArguments;
}

void main() {
  initializeReflection();

  group('closed record types', () {
    test('a record', () {
      expect(reflectedTypeArgumentsOf('records'), [typeOf<(double, int)>()]);
    });

    test('a record with one positional field', () {
      expect(reflectedTypeArgumentsOf('oneField'), [typeOf<(int,)>()]);
    });

    test('a record with a named field', () {
      expect(reflectedTypeArgumentsOf('namedField'), [
        typeOf<(int, {String name})>(),
      ]);
    });

    test('a nullable record: its top-level `?` is not part of the reflected '
        'type, as for a class type (`Box<int?>` reflects `int`)', () {
      expect(reflectedTypeArgumentsOf('nullableRecords'), [
        typeOf<(double, int)>(),
      ]);
    });

    test('a nullable field inside a record keeps its `?`', () {
      expect(reflectedTypeArgumentsOf('innerNullable'), [
        typeOf<(int?, void Function()?)>(),
      ]);
    });
  });

  group('closed function types', () {
    test('a function', () {
      expect(reflectedTypeArgumentsOf('callbacks'), [
        typeOf<void Function()>(),
      ]);
    });

    test('a function with a required named parameter', () {
      expect(reflectedTypeArgumentsOf('requiredNamed'), [
        typeOf<int Function(String, {required bool flag})>(),
      ]);
    });

    test('a nullable function with an optional parameter (top-level `?` '
        'dropped, as for a class type)', () {
      expect(reflectedTypeArgumentsOf('nullableFunctions'), [
        typeOf<String Function([int])>(),
      ]);
    });
  });

  test('nested in a class type argument: no longer makes the whole type '
      'unsupported; the class argument is reflected as a class argument always '
      'is, in its fully dynamic instantiation', () {
    expect(reflectedTypeArgumentsOf('nested'), [String, Box]);
  });

  test('nested in the argument itself: a record of a record and a function '
      'taking a record', () {
    expect(reflectedTypeArgumentsOf('nestedDirect'), [
      typeOf<((int, String), void Function((double,)))>(),
    ]);
  });

  group('open types, naming the class\'s type parameter', () {
    test('a record: no reflected type arguments', () {
      expect(() => reflectedTypeArgumentsOf('openRecord'), throwsA(anything));
    });

    test('a function: no reflected type arguments', () {
      expect(
        () => reflectedTypeArgumentsOf('openFunction'),
        throwsA(anything),
      );
    });
  });
}
