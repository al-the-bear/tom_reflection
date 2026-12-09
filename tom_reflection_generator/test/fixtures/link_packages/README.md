# Link fixture packages

Inputs of `test/link_step_test.dart`, copied to a temporary directory and
generated there; nothing is generated here.

- `link_bottom` — a reflector (with `superclassQuantifyCapability`, so `Object`
  is covered and only a seed can hold it) and the base class `Animal`.
- `link_left` — `Dog extends Animal`; depends on `link_bottom`.
- `link_right` — `Cat extends Animal`; depends on `link_bottom`.
- `link_app` — `Puppy extends Dog`; depends on `link_left` and `link_right`:
  a chain of three packages and a diamond. `bin/main.dart` is the linked seed's
  entry point, `bin/whole.dart` the whole-program reference; both print the
  same report (`bin/report.dart`).

The three library packages opt into a segment (`reflection_segment: true`);
`link_app` does not, so its classes go into the seed.
