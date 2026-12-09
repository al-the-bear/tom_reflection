/// The bottom of the link fixture: the reflector and the base class.
library;

import 'package:tom_reflection/tom_reflection.dart';

class LinkReflector extends Reflection {
  const LinkReflector()
    : super(
        invokingCapability,
        declarationsCapability,
        typeRelationsCapability,
        typeCapability,
        reflectedTypeCapability,
        superclassQuantifyCapability,
      );
}

const linkReflector = LinkReflector();

@linkReflector
class Animal {
  String sound() => '...';

  String name() => 'animal';
}
