/// The program's own package: `Puppy extends Dog`, generated into the seed.
library;

import 'package:link_bottom/link_bottom.dart';
import 'package:link_left/link_left.dart';

@linkReflector
class Puppy extends Dog {
  String play() => 'tug';
}
