// Registers the segments of seg_base and seg_app and reports.
import 'package:seg_app/src/seg_app.reflection_segment.dart' as app;
import 'package:seg_base/src/seg_base.reflection_segment.dart' as base;
import 'package:tom_reflection/generated.dart' as r;

import 'report.dart';

void main() {
  r.registerReflectionData(
    base.reflectionSegment,
    memberSymbolMap: base.reflectionSegmentMemberSymbols,
    segment: base.reflectionSegmentName,
  );
  r.registerReflectionData(
    app.reflectionSegment,
    memberSymbolMap: app.reflectionSegmentMemberSymbols,
    segment: app.reflectionSegmentName,
  );
  report();
}
