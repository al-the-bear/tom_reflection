# Tom Reflector Analyzer CLI Usage Guide

> **Name:** tom_reflector was called `tom_analyzer`, and tom_reflector_model
> `tom_analyzer_model`, before the rename; no `tom_analyzer` package exists.
> Only the analyzer tool's buildkit section and configuration file keep the
> old name: `tom_analyzer:` and `tom_analyzer.yaml`.

Guide to analyzing Dart code with `reflection_analyzer`, the analyzer command of tom_reflector.

---

## Table of Contents

1. [Overview](#overview)
2. [Installation](#installation)
3. [Quick Start](#quick-start)
4. [Command-Line Options](#command-line-options)
5. [Configuration (buildkit.yaml)](#configuration-buildkityaml)
6. [Navigation Options](#navigation-options)
7. [Examples](#examples)
8. [Output Formats](#output-formats)
9. [Related Tools](#related-tools)

---

## Overview

`reflection_analyzer` is a standalone CLI tool that analyzes a Dart package's barrel file and writes the structured result (the tom_reflector_model `AnalysisResult`) as YAML or JSON. It reads the optional `tom_analyzer:` section of `buildkit.yaml` and scans multi-project workspaces with the standard Tom build navigation.

### Key Features

- **Barrel file analysis** — Resolves exports, re-exports, and type information
- **YAML/JSON output** — Machine-readable structured analysis results
- **Multi-project support** — Runs every Dart project below the scan; a project without a `tom_analyzer:` section is analyzed from its `lib/<package>.dart`
- **Standard navigation** — Uses `tom_build_base` navigation options (`-R`, `-s`, `-p`, etc.)
- **Config-driven** — Settings in `buildkit.yaml`, overridden on the command line

---

## Installation

### Compiled Binary

After workspace compilation, the binary is available at:

```bash
$TOM_BINARY_PATH/<platform>/reflection_analyzer
```

### Running from Source

```bash
cd tom_reflector
dart pub get
dart run bin/reflection_analyzer.dart [options]
```

There is no `buildkit :analyzer` command; `reflection_analyzer` is the
analysis command. Its buildkit section and configuration file keep the name
tom_reflector had before its rename, `tom_analyzer:` and `tom_analyzer.yaml`.

---

## Quick Start

### 1. Optionally, name the barrel in `buildkit.yaml`

```yaml
tom_analyzer:
  barrels:
    - lib/my_package.dart
```

Without it the barrel is `lib/<package-name>.dart`.

### 2. Run the analyzer

```bash
# From the project directory
reflection_analyzer

# Or scan the whole workspace
reflection_analyzer -R
```

### 3. Output

By default, analysis output is written to stdout in YAML format. Use `--output` to write to a file.

---

## Command-Line Options

### Tool Options

| Option | Short | Default | Description |
| --- | --- | --- | --- |
| `--barrel=<path>` | | *(config, else `lib/<package>.dart`)* | Barrel file to analyze |
| `--output=<path>` | | *(stdout)* | Output file path |
| `--format=<fmt>` | `-f` | `yaml` | Output format: `yaml` or `json` |
| `--snapshot` | | off | Record the Dart SDK and analyzer versions as `unrecorded`, for a committed snapshot |

### Common Options

| Option | Short | Description |
| --- | --- | --- |
| `--verbose` | `-v` | Verbose output |
| `--dry-run` | `-n` | Show what would be written, write nothing |
| `--list` | `-l` | List the projects the run would visit, run nothing (not shown by `--help`) |
| `--help` | `-h` | Show the help |
| `--version` | | Show the version |
| `--completion=<shell>` | | Print a completion script (`bash`, `zsh` or `fish`) |
| `--dump-definitions` | | Print the tool's definition as YAML |
| `--nested` | | Single-project mode for a tool started by another (no traversal) |

### Subcommands

| Command | Description |
| --- | --- |
| `help` | Show full usage information |
| `version` | Show version information |

### Override Precedence

CLI flags override `buildkit.yaml` values:

1. `buildkit.yaml` `tom_analyzer:` section is loaded first
2. `--barrel` overrides `barrels` from config; without either, the barrel is
   `lib/<package-name>.dart`
3. `--output` overrides `output_file` from config
4. `--format` overrides `output_format` from config
5. `workspace_root` defaults to the project path if not set

---

## Configuration (buildkit.yaml)

The `tom_analyzer:` section in `buildkit.yaml` supports the following keys:

### Basic Configuration

```yaml
tom_analyzer:
  barrels:
    - lib/my_package.dart
  output_format: yaml           # 'yaml' or 'json'
  output_file: doc/analysis.yaml  # Optional output path
  workspace_root: ../..         # Workspace root for resolving packages
```

### Re-Export Control

```yaml
tom_analyzer:
  barrels:
    - lib/my_package.dart

  # Follow all re-exports (default)
  follow_re_exports: true

  # Or follow only specific packages
  follow_re_exports:
    - package_a
    - package_b

  # Skip re-exports from specific packages
  skip_re_exports:
    - dart.core
    - some_external_package

  # Include deprecated members in output
  include_deprecated_members: false
```

### Configuration Reference

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `barrels` | `List<String>` | `[]` | Barrel file(s) to analyze |
| `output_format` | `String` | `'yaml'` | Output format: `yaml` or `json` |
| `output_file` | `String?` | `null` | Output file path (null = stdout) |
| `workspace_root` | `String?` | *(project path)* | Workspace root for resolving packages |
| `follow_re_exports` | `bool` / `List<String>` | `true` | Follow re-exports globally or for specific packages |
| `skip_re_exports` | `List<String>` | `[]` | Package re-exports to skip |
| `include_deprecated_members` | `bool` | `false` | Include `@deprecated` members |

---

## Navigation Options

`reflection_analyzer` uses the standard `tom_build_base` navigation system, shared across all Tom build tools. For full details on execution modes, project discovery, and all navigation flags, see the [CLI Tools Navigation Guide](../../../basics/tom_build_base/doc/cli_tools_navigation.md) and the [Build Base User Guide](../../../basics/tom_build_base/doc/build_base_user_guide.md).

### Navigation Flags

| Option | Short | Description |
| --- | --- | --- |
| `--scan=<path>` | `-s` | Starting path(s) of the scan; several comma-separated |
| `--recursive` | `-r` | Also scan inside projects for nested projects (test fixtures) |
| `--not-recursive` | | Do not recurse (overrides `-r`) |
| `--recursion-exclude=<pattern>` | | Patterns to skip during descent |
| `--project=<pattern>` | `-p` | Project names or IDs to include |
| `--exclude-projects=<name>` | | Project names to exclude |
| `--exclude=<pattern>` | `-x` | Path patterns to exclude |
| `--group=<name>` | | Only projects of these groups (git repositories, `buildkit_group.yaml` folders) |
| `--nature=<name>` | | Only projects of these natures (`dart_package`, ...) |
| `--allow-empty` | | Succeed when a `--project` selector matches nothing |
| `--build-order` | `-b` | Dependency order (the default) |
| `--include-dev` / `--exclude-dev` | | Count `dev_dependencies` in the order, or not (the default) |
| `--no-skip` | | Ignore skip markers (`tom_skip.yaml`, `_skip.yaml`) |
| `--include-test-projects` / `--test-projects-only` | | Include `zom_` test projects / only those |
| `--root=<path>` | `-R` | The workspace root to run from; bare `-R` finds it |
| `--jobs=<n>` | | Projects run at once where they are independent |
| `--modes=<mode>` | | Active modes for mode-specific defines (`DEV`, `CI`) |

### Default Behavior

Run in a project directory, the tool analyzes that project. Run in a folder
that holds several, it visits every Dart project below it in dependency
order; `reflection_analyzer --list` shows which.

### Project Detection

Every Dart project (a folder with a `pubspec.yaml`) is analyzed; its
`buildkit.yaml` `tom_analyzer:` section, when it has one, names the barrel and
the other settings.

---

## Examples

### Basic Analysis

```bash
# Analyze current project (reads buildkit.yaml)
reflection_analyzer

# Analyze with verbose output
reflection_analyzer -v
```

### Workspace Operations

```bash
# Process all projects from workspace root
reflection_analyzer -R

# List the projects a workspace run would visit
reflection_analyzer -R -l

# Process specific project by name
reflection_analyzer -p my_package

# Process projects matching a glob pattern
reflection_analyzer -p "tom_*" -r
```

### Output Control

```bash
# Override barrel on command line
reflection_analyzer --barrel lib/my_lib.dart

# Output as JSON
reflection_analyzer --barrel lib/my_lib.dart --format json

# Write to file
reflection_analyzer --output doc/analysis.yaml

# A committed snapshot: no tool versions in it
reflection_analyzer --snapshot --output lib/main.analysis.yaml
```

### Scanning

```bash
# Scan a specific directory recursively
reflection_analyzer -s packages/ -r

# Scan excluding certain projects
reflection_analyzer -R --exclude-projects "test_*"
```

---

## Output Formats

### YAML Output (default)

Structured YAML containing library, class, enum, extension, and function definitions with full type information, documentation, and metadata.

### JSON Output

Same structure as YAML but in JSON format. Useful for programmatic consumption.

---

## Related Tools

- **`reflector`** — Generates `.r.dart` reflection code. See [reflector_usage_guide.md](reflector_usage_guide.md).
- **Tom Build Base** — Shared navigation infrastructure used by all Tom build tools.
  - [CLI Tools Navigation Guide](../../../basics/tom_build_base/doc/cli_tools_navigation.md) — Full reference for execution modes and navigation options
  - [Build Base User Guide](../../../basics/tom_build_base/doc/build_base_user_guide.md) — Configuration loading, project discovery, and tool creation

```bash
# Run reflector instead of the analyzer
reflector --help
```
