/// The right side of the diamond: `Cat extends Animal`.
library;

import 'package:link_bottom/link_bottom.dart';

@linkReflector
class Cat extends Animal {
  @override
  String sound() => 'meow';
}
