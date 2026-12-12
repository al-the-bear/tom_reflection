/// Record and function types as reflected type arguments, closed ones
/// (record_function_type_arguments_test).
library;

import 'package:tom_reflection/tom_reflection.dart';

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

@reflector
class Box<X> {}

@reflector
class Holder<T> {
  Box<(double, int)>? record;
  Box<void Function()>? function;
  Box<((int, String), int Function({required bool flag}))>? nested;
}

void main() {
  print(reflector.reflectType(Holder));
}
