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

  @Tagged(label: 'tagged')
  String tagged() => 'tagged';

  /// A member typed by a class of another segment, beside one typed by an
  /// instantiation the segment writes into its own `types`: their reflected
  /// types must not be confused.
  Base? parent;

  List<String> tags = const [];

  Base self() => this;

  /// Defaults in exponent form, one naming another package's constant.
  double scaled({
    double factor = 1e-3,
    double limit = 2.5e10,
    double tolerance = defaultTolerance,
    double offset = -1e-3,
    int steps = - -1,
  }) => factor * limit * tolerance + offset * steps;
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
