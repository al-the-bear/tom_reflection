/// The base package of the segment fixture: a reflector, a base class, a mixin
/// class, a constant and an annotation another package uses.
library;

import 'package:tom_reflection/tom_reflection.dart';

class SegReflector extends Reflection {
  const SegReflector()
    : super(
        invokingCapability,
        declarationsCapability,
        typeRelationsCapability,
        typeCapability,
        reflectedTypeCapability,
        metadataCapability,
      );
}

const segReflector = SegReflector();

/// The default value a class of another package names.
const defaultName = 'anonymous';

/// An annotation a method of another package carries.
class Marker {
  const Marker(this.label);

  final String label;
}

@segReflector
class Base {
  String hello() => 'base';

  int get count => 1;

  String shared() => 'from base';
}

@segReflector
mixin class Greeting {
  String greet() => 'hi';
}
