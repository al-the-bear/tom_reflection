/// The program's own package: `Puppy extends Dog`, generated into the seed.
library;

import 'package:link_bottom/link_bottom.dart';
import 'package:link_left/link_left.dart';

@linkReflector
class Puppy extends Dog {
  String play() => 'tug';

  /// Members typed by classes of linked segments, beside one typed by an
  /// instantiation the seed writes into its own `types`: their reflected
  /// types must not be confused.
  Dog? pal;

  List<String> toys = const [];

  Animal mother() => Animal();
}
