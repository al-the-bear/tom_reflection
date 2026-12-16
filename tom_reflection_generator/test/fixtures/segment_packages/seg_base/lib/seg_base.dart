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

/// A default value in exponent form, named by another package: a constant
/// must be written the same on every host (as Flutter's `Tolerance` once was
/// not: `1e-3` on one host, `0.001` on another).
const defaultTolerance = 1e-3;

/// A generic annotation another package uses with an inferred type argument,
/// as tom_core_server's `TomEndpoint<requestType, resultType>`: the segment
/// refers to its constructor instantiated (`Tagged<dynamic>`), and must hash
/// it as declared (`Tagged<T>`), as the link check does (reflection rfxseg1).
class Tagged<T> {
  const Tagged({this.label = ''});

  final String label;
}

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

/// Constructor defaults in exponent form, as Flutter's `Tolerance` has them.
@segReflector
class Tolerance {
  const Tolerance({
    this.distance = 1e-3,
    this.time = 1E-3,
    this.velocity = defaultTolerance,
  });

  final double distance;
  final double time;
  final double velocity;
}
