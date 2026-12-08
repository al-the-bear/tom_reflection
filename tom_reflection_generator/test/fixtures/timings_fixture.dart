/// Generator input fixture for `generation_timings_test.dart`: a reflector
/// whose capabilities reach every phase the `--timings` breakdown measures —
/// metadata (an annotation with a constant argument), declarations with a
/// constant default value, reflected and annotated types (one of them from the
/// SDK, so the breakdown has two origins).
///
/// This file is **not** a test: it is the input the timings test runs the real
/// generator over, with and without timings. It has a `main()` because the
/// pipeline only generates for libraries with an entry point.
library;

import 'package:tom_reflection/tom_reflection.dart';

class TimingsReflection extends Reflection {
  const TimingsReflection()
    : super(
        invokingCapability,
        typingCapability,
        reflectedTypeCapability,
        typeAnnotationQuantifyCapability,
        metadataCapability,
      );
}

const timingsReflection = TimingsReflection();

/// An annotation with a constant argument, so metadata extraction evaluates
/// a constant.
class Label {
  const Label(this.text);

  final String text;
}

@timingsReflection
@Label('order')
class Order {
  Order([this.quantity = 1]);

  @Label('quantity')
  int quantity;

  /// An SDK type annotation, quantified into the mirror set.
  DateTime placed = DateTime(2026);

  List<String> notes = const [];

  String describe({String prefix = '#'}) => '$prefix$quantity';
}

void main() {}
