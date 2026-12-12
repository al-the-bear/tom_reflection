/// A class with a mixin application in its superclass chain, `C extends S with
/// M`, covered with its supertypes: the generator mirrors the synthetic
/// application `S with M` (mixin_application_test).
library;

import 'package:tom_reflection/tom_reflection.dart';

class Reflector extends Reflection {
  const Reflector()
    : super(
        invokingCapability,
        declarationsCapability,
        typeRelationsCapability,
        superclassQuantifyCapability,
      );
}

const reflector = Reflector();

class S {
  int s = 1;
}

mixin M {
  int m = 2;
}

mixin N {
  int n = 3;
}

@reflector
class C extends S with M {}

/// Two applications in a chain: `S with M` and `S with M, N`.
@reflector
class D extends S with M, N {}

void main() {
  print(reflector.reflectType(C));
}
