/// The left side of the diamond: `Dog extends Animal`.
library;

import 'package:link_bottom/link_bottom.dart';

@linkReflector
class Dog extends Animal {
  @override
  String sound() => 'woof';

  String fetch() => 'ball';
}
