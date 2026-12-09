/// Generator input fixture for `summary_reflector_test.dart`: reflectors in
/// each form the generator reads capabilities from.
///
/// - [VarargsReflection] gives its capabilities as `super(...)` arguments, one
///   of them with a name pattern (a field of the capability object);
/// - [ListReflection] gives them as `super.fromList(const [...])` and is used
///   as a constructor annotation, with no variable holding an instance;
/// - [UnusedReflection] annotates nothing: its instance is only the `const`
///   variable [unusedReflection].
///
/// This file is **not** a test: it is the input the test runs the real
/// generator over. It has a `main()` because the pipeline only generates for
/// libraries with an entry point.
library;

import 'package:tom_reflection/tom_reflection.dart';

class VarargsReflection extends Reflection {
  const VarargsReflection()
    : super(
        const InstanceInvokeCapability(r'^describe$'),
        declarationsCapability,
        typeAnnotationQuantifyCapability,
      );
}

const varargsReflection = VarargsReflection();

class ListReflection extends Reflection {
  const ListReflection()
    : super.fromList(const [invokingCapability, metadataCapability]);
}

class UnusedReflection extends Reflection {
  const UnusedReflection() : super(typingCapability);
}

const unusedReflection = UnusedReflection();

@varargsReflection
class Order {
  Order(this.quantity);

  int quantity;

  String describe() => '#$quantity';

  String hidden() => '';
}

@ListReflection()
class Customer {
  const Customer(this.name);

  final String name;
}

void main() {}
