// Installs a seed linked against the segments of seg_base and seg_app (its
// own data holds only what no segment does) and reports.
import 'linked.reflection.dart';
import 'report.dart';

void main() {
  initializeReflection();
  report();
}
