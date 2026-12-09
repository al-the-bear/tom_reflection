/// The application package of the segment fixture.
library;

import 'package:seg_base/seg_base.dart';
import 'package:tom_reflection/tom_reflection.dart';

@segReflector
class Child extends Base {
  @override
  String hello() => 'child';

  @Marker('who')
  String who({String name = defaultName}) => name;
}

@segReflector
class Mixed extends Base with Greeting {
  String own() => 'mixed';
}

class SecondReflector extends Reflection {
  const SecondReflector() : super(instanceInvokeCapability, typeCapability);
}

const secondReflector = SecondReflector();

@secondReflector
class Other {
  String id() => 'other';
}

/// Covers every subtype in the program: it gets no segment.
class WholeReflector extends Reflection {
  const WholeReflector()
    : super(instanceInvokeCapability, subtypeQuantifyCapability);
}

@WholeReflector()
class Whole {}
