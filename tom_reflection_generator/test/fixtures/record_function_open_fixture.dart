/// Record and function types as reflected type arguments, open ones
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
  Box<(double, T)>? record;
  Box<T Function()>? function;
}

void main() {
  print(reflector.reflectType(Holder));
}
