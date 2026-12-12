// Copyright (c) 2026. Use of this source code is governed by a BSD-style
// license that can be found in the LICENSE file.

// The type mirror of a field or parameter whose type is a generic class
// (`Box<B> box`) is an instantiated generic class mirror: its reflectedType is
// the declared type (`Box<B>`), and without `reflectedTypeCapability` it has
// none. (reflection rtgen1: it reported the runtime type of a `Type` object,
// and `hasReflectedType` was true even without the capability.)

library test_reflection.test.generic_variable_type_test;

import 'package:test/test.dart';
import 'package:tom_reflection/tom_reflection.dart';

import 'generic_variable_type_test.reflection.dart';

class Reflector extends Reflection {
  const Reflector()
    : super(
        reflectedTypeCapability,
        invokingCapability,
        typeCapability,
        typeRelationsCapability,
        declarationsCapability,
      );
}

class NoReflectedTypes extends Reflection {
  const NoReflectedTypes()
    : super(invokingCapability, typeCapability, declarationsCapability);
}

const reflector = Reflector();
const noReflectedTypes = NoReflectedTypes();

@reflector
@noReflectedTypes
class Box<T> {}

@reflector
@noReflectedTypes
class B {}

@reflector
@noReflectedTypes
class Holder {
  Box<B> box = Box<B>();
  Box<B>? maybeBox;

  void take(Box<B> parameter, [Box<B>? maybeParameter]) {}
}

void main() {
  initializeReflection();

  group('with reflectedTypeCapability', () {
    final holder = reflector.reflectType(Holder) as ClassMirror;
    final take = holder.declarations['take'] as MethodMirror;

    test('a field of a generic type: the declared type', () {
      final type = (holder.declarations['box'] as VariableMirror).type;
      expect(type.hasReflectedType, isTrue);
      expect(type.reflectedType, Box<B>);
    });

    test('a nullable field of a generic type: the variable\'s reflected '
        'type', () {
      final field = holder.declarations['maybeBox'] as VariableMirror;
      expect(field.type.hasReflectedType, isTrue);
      expect(field.type.reflectedType, field.reflectedType);
      expect(field.type.reflectedType, isNot(Type));
    });

    test('a parameter of a generic type: the declared type', () {
      final type = take.parameters[0].type;
      expect(type.hasReflectedType, isTrue);
      expect(type.reflectedType, Box<B>);
    });

    test('a nullable optional parameter of a generic type: the parameter\'s '
        'reflected type', () {
      final parameter = take.parameters[1];
      expect(parameter.type.reflectedType, parameter.reflectedType);
    });

    test('the type arguments and the generic class stay as they were', () {
      final type =
          (holder.declarations['box'] as VariableMirror).type as ClassMirror;
      expect(type.reflectedTypeArguments, [B]);
      expect(type.originalDeclaration.simpleName, 'Box');
    });
  });

  group('without reflectedTypeCapability', () {
    final holder = noReflectedTypes.reflectType(Holder) as ClassMirror;

    test('a field of a generic type has no reflected type', () {
      final type = (holder.declarations['box'] as VariableMirror).type;
      expect(type.hasReflectedType, isFalse);
    });

    test('a parameter of a generic type has no reflected type', () {
      final take = holder.declarations['take'] as MethodMirror;
      expect(take.parameters[0].type.hasReflectedType, isFalse);
    });
  });
}
