# Analyzer Demo

A self-contained test project demonstrating tom_reflector's two tools, the
analyzer (`reflection_analyzer`) and the reflection generator (`reflector`), on
one sample library.

## What it Contains

- `lib/sample_code.dart` - Sample Dart code with various constructs:
  - 2 enums (Weekday, Priority)
  - 2 mixins (Validatable, Serializable)
  - 2 abstract classes (Entity, Repository)
  - 4 concrete classes (User, Task, Result)
  - 2 extensions (StringExtensions, ListExtensions)
  - 4 top-level functions
  - 3 type aliases
- `lib/sample_code.analysis.yaml` - The committed analysis snapshot.
- `lib/sample_code.r.dart` - The committed reflection output.
- `buildkit.yaml` - The barrel both tools read (`tom_analyzer:` and
  `tom_reflector:` sections).

## Usage

1. Install dependencies:

   ```bash
   dart pub get
   ```

2. Regenerate the analysis snapshot:

   ```bash
   dart run tom_reflector:reflection_analyzer --snapshot \
     --barrel lib/sample_code.dart --output lib/sample_code.analysis.yaml
   ```

3. Regenerate the reflection output:

   ```bash
   dart run tom_reflector:reflector --output lib/sample_code.r.dart
   ```

## Notes

- The **analysis output** (`sample_code.analysis.yaml`) is the primary output.
- The **reflection output** (`sample_code.r.dart`) may have compilation issues
  for advanced edge cases (abstract classes, read-only properties, generics);
  these are known limitations of the reflection generator.
