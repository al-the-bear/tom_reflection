/// Tom Analyzer v2 — Tool definition using tom_build_base v2.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../version.versioner.dart';

// =============================================================================
// Tool-specific Options
// =============================================================================

/// Tool-specific options of the analyzer tool ([analyzerTool]); the
/// `reflection_analyzer` command uses them too.
const analyzerOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'barrel',
    description: 'Barrel file to analyze (overrides config)',
    valueName: 'path',
  ),
  OptionDefinition.option(
    name: 'output',
    description: 'Output file path',
    valueName: 'path',
  ),
  OptionDefinition.flag(
    name: 'snapshot',
    description:
        'Write a committed snapshot: the Dart SDK and analyzer versions are '
        'recorded as "unrecorded", so the file changes only with the code',
  ),
  OptionDefinition.option(
    name: 'format',
    abbr: 'f',
    description: 'Output format: yaml or json (default: yaml)',
    valueName: 'fmt',
  ),
];

// =============================================================================
// Tool Definition
// =============================================================================

/// The analyzer tool of tom_reflector: a package's analysis (the
/// tom_reflector_model `AnalysisResult`) from the barrels of its
/// `tom_analyzer:` buildkit section.
///
/// `tom_analyzer` is the package's name before it became tom_reflector; the
/// tool and its buildkit section keep it, so existing `tom_analyzer:` sections
/// keep working. No package of that name exists. No binary runs this
/// definition: the analysis command is `reflection_analyzer`
/// ([reflectionAnalyzerTool]), which reads the same section.
final analyzerTool = ToolDefinition(
  name: 'tom_analyzer',
  description: 'Dart code analysis tool',
  version: AnalyzerVersionInfo.version,
  mode: ToolMode.singleCommand,
  worksWithNatures: {DartProjectFolder},
  features: const NavigationFeatures(
    projectTraversal: true,
    gitTraversal: false,
    recursiveScan: true,
    interactiveMode: false,
    // SCF11: `-n` previews what would be written (see output_writer.dart).
    dryRun: true,
    jsonOutput: false,
    verbose: true,
  ),
  globalOptions: analyzerOptions,
  helpFooter: '''
Configuration:
  Reads from buildkit.yaml file with the following structure:

  tom_analyzer:
    barrels:
      - lib/my_package.dart
    output_format: yaml

Related:
  For reflection generation, use reflector:
    reflector --help
''',
);
