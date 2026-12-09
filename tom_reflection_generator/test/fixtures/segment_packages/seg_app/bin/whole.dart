// Installs the whole-program data generated for this entry point and
// reports: the reference the segments are compared with.
import 'report.dart';
import 'whole.reflection.dart';

void main() {
  initializeReflection();
  report();
}
