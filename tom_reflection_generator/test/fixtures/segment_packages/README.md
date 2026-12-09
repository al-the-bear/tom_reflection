# Segment fixture packages

Inputs of `test/segment_generation_test.dart`, copied to a temporary directory
and generated there; nothing is generated here.

- `seg_base` — a reflector shared by both packages, a base class, a mixin
  class, a constant and an annotation class.
- `seg_app` — depends on `seg_base`: a class extending its base class, a class
  applying its mixin, a default value naming its constant and a method carrying
  its annotation; a second reflector; and a reflector with
  `subtypeQuantifyCapability`, which gets no segment. `bin/main.dart` registers
  both packages' segments and reflects across them.

Both opt into a segment with `reflection_segment: true` in `build.yaml`.
