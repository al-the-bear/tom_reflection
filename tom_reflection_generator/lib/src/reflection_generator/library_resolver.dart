// Copyright (c) 2024. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// Abstraction layer for library resolution in the reflection generator.
///
/// This allows the reflection generator to work with both:
/// - build_runner's Resolver (for integration with build system)
/// - Standalone analyzer (for CLI usage without build_runner)
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:path/path.dart' as p;

/// Represents a file identifier with package name and path.
///
/// This is an abstraction over build_runner's AssetId that can work
/// standalone without the build package dependency.
class FileId {
  /// The package name containing this file.
  final String package;

  /// The path within the package (e.g., 'lib/src/foo.dart'), always with `/`
  /// as separator, on every platform.
  final String path;

  /// Creates a file identifier; [path] uses `/` as separator.
  const FileId(this.package, this.path);

  /// The identifier of the file at [filePath], a platform path below
  /// [packageRoot] (the package's folder). [context] is the platform's path
  /// style (default: this platform's).
  ///
  /// Why: [path] takes part in `/`-based arithmetic (`lib/` prefixes, the
  /// relative imports of a generated file). A Windows path (`example\x.dart`)
  /// stored as it is reads as one segment there, and a seed's imports come
  /// out relative to the package root instead of to the seed.
  factory FileId.forFile(
    String package,
    String filePath, {
    required String packageRoot,
    p.Context? context,
  }) {
    final style = context ?? p.context;
    final relative = style.relative(filePath, from: packageRoot);
    return FileId(package, p.posix.joinAll(style.split(relative)));
  }

  /// The path that imports this file from a library at [from] of the same
  /// package: relative to [from]'s folder, with `/` as separator.
  String importPathFrom(FileId from) =>
      p.posix.relative(path, from: p.posix.dirname(from.path));

  /// Creates a new FileId with a different extension.
  FileId changeExtension(String newExtension) {
    final basePath = path.endsWith('.dart')
        ? path.substring(0, path.length - 5)
        : path;
    return FileId(package, '$basePath$newExtension');
  }

  /// The package URI for this file.
  Uri get uri {
    if (path.startsWith('lib/')) {
      return Uri.parse('package:$package/${path.substring(4)}');
    }
    return Uri.parse('package:$package/$path');
  }

  @override
  String toString() => '$package|$path';

  @override
  bool operator ==(Object other) =>
      other is FileId && other.package == package && other.path == path;

  @override
  int get hashCode => Object.hash(package, path);
}

/// Abstract interface for resolving library information.
///
/// Implementations provide access to analyzed libraries and their
/// package/path information without depending on build_runner.
abstract class LibraryResolver {
  /// Gets the FileId for a library element.
  ///
  /// Returns null if the library's location cannot be determined.
  Future<FileId?> fileIdForElement(LibraryElement library);

  /// Gets a library element for a FileId.
  ///
  /// Throws if the library cannot be resolved.
  Future<LibraryElement> libraryFor(FileId fileId);

  /// Gets the AST node for an element.
  ///
  /// Returns null for synthetic elements.
  Future<AstNode?> astNodeFor(Fragment fragment, {bool resolve = false});

  /// Checks if a library can be imported from another location.
  ///
  /// Returns true if [library] can be imported from [fromFile].
  Future<bool> isImportable(LibraryElement library, FileId fromFile);

  /// Gets all libraries visible from the project.
  Future<List<LibraryElement>> get libraries;

  /// Resolves a specific [filePath] and returns its library element.
  ///
  /// Returns `null` **only** when the file genuinely has no resolvable library
  /// (e.g. it is a part file, or the analyzer produced a non-library result).
  /// That is a benign skip.
  ///
  /// Throws when resolution itself fails — for example a corrupt analyzer
  /// summary in the cache. A thrown exception is a hard failure that callers
  /// MUST surface loudly and MUST NOT collapse into a benign "skipped" outcome:
  /// a run that regenerates nothing while reporting success is strictly worse
  /// than a loud crash, because it leaves a stale `.reflection.dart` in place.
  Future<LibraryElement?> resolveFile(String filePath);
}
