/// The versions an analysis result records as having produced it
/// (`AnalysisResult.dartSdkVersion`, `.analyzerVersion`).
library;

import 'dart:io';

/// The version of package:analyzer tom_reflector resolves (its
/// `pubspec.lock`), written in at build time: an AOT-compiled `reflector` or
/// `reflection_analyzer` cannot read the analyzer's pubspec at run time.
/// `test/analyzer/tool_versions_test.dart` fails when the lock moves past it.
const analyzerPackageVersion = '14.7.0';

/// The Dart SDK this process runs on, e.g. `3.13.7`.
String get runningDartSdkVersion => Platform.version.split(' ').first;
