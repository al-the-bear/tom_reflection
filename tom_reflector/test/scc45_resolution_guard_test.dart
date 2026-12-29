// REPO-WIDE GUARD (tom_reflector) — no package in tom_ai/reflection resolves
// a tom_* version behind one already in the pub cache.
//
// This is the reflection repo's own copy of the d4rt repo's
// `tom_d4rt_ast/test/scc45_resolution_guard_test.dart`, which is the model and
// carries the full history of the defect family, taken through the ai_build
// repo's copy (`tom_specs_clitool/test/`). What follows states only what this
// copy needs to be read on its own.
//
// WHY A FROZEN LOCK MATTERS. `dart pub get` is LOCK-PRESERVING: a lower-bound
// constraint admits every newer release without ever selecting one once a lock
// exists. A lock is per-machine and its staleness invisible in review: two
// hosts run the same suite against different dependency sets and nothing
// records which. A suite green against a frozen lock certifies a version
// nobody installs.
//
// WHAT THIS REPO HAD, measured 2026-09-22: 36 frozen resolutions across 21
// packages, the most in the workspace, most of them in FIXTURES —
// `tom_reflector`'s build examples each carry their own lock, so what they
// build resolved something else entirely from what `tom_reflector` resolves.
// The analyzer-14 move and the sweep that added this file cleared them; the
// last was tom_reflection_generator's lock on tom_reflection 1.1.0. The sweep
// also found the engine-1 samples DECLARING a floor below the release they
// run against; F-SCC45-4 keeps both from recurring.
//
// WHY IT LIVES HERE. `tom_reflector`'s suite is run routinely and the package
// is not published (`publish_to: none`), so a guard that walks sibling
// packages costs nobody anything. `tom_reflection_test` would be the obvious
// host, but its generator configuration makes every `test/**_test.dart` a
// reflection target. The guard skips when the repo root is not reachable.
//
// THE CACHE PROVES A VERSION WAS ON HAND, NOT THAT IT WAS ADMISSIBLE. A newer
// release can require something no lock here can take — typically a new
// analyzer major. Such a range is HELD BACK, with the todo that lifts it;
// F-SCC45-5 fails once a hold no longer holds any lock back.
//
// MANY GUARDS, NOT ONE. A single workspace guard would need one exception list
// spanning a dozen repos with no owner; each repo carries its own copy with its
// own owner-named list. `buildkit :locks --check --all --path tom_ai/reflection` is the
// same question asked read-only from outside.
//
// ZERO NEW DEPENDENCIES, like the model: the lock is parsed by indentation,
// since it is machine-written and its shape is fixed.
import 'dart:io';

import 'package:test/test.dart';

/// Packages whose presence identifies the reflection repo root.
const _repoMarkers = [
  'tom_reflection',
  'tom_reflection_generator',
  'tom_reflector',
];

/// Only this workspace's own packages: a third-party dependency cannot suffer
/// an unpropagated publish from here.
const _ownedPrefix = 'tom_';

/// Packages exempted from F-SCC45-2, each naming the todo that owns the
/// unfreeze. AN EXCEPTION WITHOUT AN OWNER IS A LEAK: if you add one and cannot
/// name that todo, file it first.
///
/// EMPTY, and that is the intended resting state — F-SCC45-3 deletes any entry
/// that stops describing a frozen lock. Keep the map rather than removing it:
/// re-deriving the shape under time pressure is how an exemption gets added
/// without an owner.
const Map<String, String> _frozenLockExceptions = <String, String>{};

/// A range of cached versions of one package that no lock here can take.
class _HeldBack {
  const _HeldBack({
    required this.from,
    required this.owner,
    required this.reason,
  });

  /// The first held-back version: it and every later one are ignored.
  final String from;

  /// The todo whose work lets the locks take them, and deletes this entry.
  final String owner;

  /// Why no lock here can resolve them.
  final String reason;
}

/// Cached versions F-SCC45-2 ignores, by package name. F-SCC45-5 fails once
/// one no longer holds any lock back.
///
/// Empty is the intended resting state. Keep the map when it empties: an
/// entry names its `owner` todo, and re-deriving the shape under time pressure
/// is how a hold gets added without one.
const Map<String, _HeldBack> _heldBackVersions = <String, _HeldBack>{};

/// The packages whose floors F-SCC45-4 holds sample and example pubspecs to:
/// this repo's published packages, which is what a sample demonstrates.
/// `tom_reflector` is not published; the samples reach it by `path:`.
const _chainPackages = {'tom_reflection', 'tom_reflection_generator'};

/// Below this many distinct cached `tom_*` packages, a pass means nothing: the
/// discriminator can only see a freeze whose newer version is cached here.
const int _minimumCachedPackages = 5;

class _Resolution {
  const _Resolution(this.name, this.source, this.version, this.dependency);
  final String name;
  final String source;
  final String version;

  /// The lock's own classification: `direct main`, `direct dev`, `direct
  /// overridden` or `transitive`.
  final String dependency;

  bool get isDirect => dependency.startsWith('direct');
}

Directory? _repoRoot() {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    if (_repoMarkers.every((p) => Directory('${dir.path}/$p').existsSync())) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}

bool _pruned(Directory dir) {
  final name = dir.path.split(Platform.pathSeparator).last;
  return name.startsWith('.') || name == 'build' || name == 'node_modules';
}

/// Every directory under [root] with a pubspec (and, when [locked], a lock).
///
/// Walks nested packages too: a fixture or sample under a package carries its
/// own ignored lock, and a guard that inspected only top-level packages would
/// report green through exactly the case that hides.
List<Directory> _packagesUnder(Directory root, {bool locked = true}) {
  final found = <Directory>[];
  void walk(Directory dir, int depth) {
    if (depth > 5 || _pruned(dir)) return;
    if (File('${dir.path}/pubspec.yaml').existsSync() &&
        (!locked || File('${dir.path}/pubspec.lock').existsSync())) {
      found.add(dir);
    }
    for (final child in dir.listSync().whereType<Directory>()) {
      walk(child, depth + 1);
    }
  }

  walk(root, 0);
  return found;
}

List<_Resolution> _lockedTomPackages(Directory package) {
  final lock = File('${package.path}/pubspec.lock');
  if (!lock.existsSync()) return const [];
  final namePattern = RegExp(r'^  ([A-Za-z0-9_]+):\s*$');
  final fieldPattern = RegExp(
    r'^    (dependency|source|version):\s*"?([^"]*)"?\s*$',
  );
  final out = <_Resolution>[];
  String? current, source, version, dependency;
  void flush() {
    if (current != null &&
        current!.startsWith(_ownedPrefix) &&
        source != null &&
        version != null) {
      out.add(_Resolution(current!, source!, version!, dependency ?? ''));
    }
    current = source = version = dependency = null;
  }

  for (final line in lock.readAsLinesSync()) {
    final name = namePattern.firstMatch(line);
    if (name != null) {
      flush();
      current = name.group(1);
      continue;
    }
    final field = fieldPattern.firstMatch(line);
    if (field == null || current == null) continue;
    switch (field.group(1)) {
      case 'source':
        source = field.group(2);
      case 'version':
        version = field.group(2);
      default:
        dependency = field.group(2);
    }
  }
  flush();
  return out;
}

int _compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .split(RegExp(r'[-+]'))
      .first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// Pub's own order: `PUB_CACHE` when set and non-empty, then the platform
/// default. The model found the Windows default the hard way — a guard that
/// looked only at `$HOME/.pub-cache` reported zero on legiondary01.
Directory _pubCacheRoot() {
  final explicit = Platform.environment['PUB_CACHE'];
  if (explicit != null && explicit.trim().isNotEmpty) {
    return Directory(explicit);
  }
  if (Platform.isWindows) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local != null && local.isNotEmpty) {
      return Directory('$local\\Pub\\Cache');
    }
  }
  return Directory('${Platform.environment['HOME'] ?? ''}/.pub-cache');
}

Directory get _hostedCache =>
    Directory('${_pubCacheRoot().path}/hosted/pub.dev');

/// The newest stable cached version of [name], or with [below] the newest one
/// older than it.
String? _newestCachedVersion(String name, {String? below}) {
  final dir = _hostedCache;
  if (!dir.existsSync()) return null;
  final prefix = '$name-';
  final stable = dir
      .listSync()
      .whereType<Directory>()
      .map((d) => d.path.split(Platform.pathSeparator).last)
      .where((n) => n.startsWith(prefix))
      .map((n) => n.substring(prefix.length))
      .where((v) => !v.contains('-') && RegExp(r'^\d').hasMatch(v))
      .where((v) => below == null || _compareVersions(v, below) < 0)
      .toList();
  if (stable.isEmpty) return null;
  stable.sort(_compareVersions);
  return stable.last;
}

String _relativeTo(Directory root, Directory dir) =>
    (dir.path.startsWith(root.path)
            ? dir.path.substring(root.path.length + 1)
            : dir.path)
        .replaceAll(r'\', '/');

/// One lock behind the cache: [package] resolves [dependency] at [locked]
/// while [cached] is in the pub cache.
class _StaleLock {
  const _StaleLock(this.package, this.dependency, this.locked, this.cached);
  final String package;
  final String dependency;
  final String locked;
  final String cached;

  @override
  String toString() =>
      '$package locks $dependency $locked while $cached is already in the '
      'pub cache';
}

/// Every lock under [root] resolving a hosted `tom_*` older than the cache
/// holds, skipping top-level packages in [exceptions] and the [heldBack]
/// ranges. THE CACHE IS THE DISCRIMINATOR: comparing against a sibling's
/// pubspec cannot tell a frozen lock from an unpublished sibling, while a newer
/// version sitting in the cache proves pub had it and did not take it.
List<_StaleLock> _staleLocks(
  Directory root,
  Map<String, String> exceptions, {
  Map<String, _HeldBack> heldBack = _heldBackVersions,
}) {
  final out = <_StaleLock>[];
  for (final package in _packagesUnder(root)) {
    final rel = _relativeTo(root, package);
    if (exceptions.containsKey(rel.split('/').first)) continue;
    for (final res in _lockedTomPackages(package)) {
      if (res.source != 'hosted') continue;
      final newest = _newestCachedVersion(
        res.name,
        below: heldBack[res.name]?.from,
      );
      if (newest != null && _compareVersions(res.version, newest) < 0) {
        out.add(_StaleLock(rel, res.name, res.version, newest));
      }
    }
  }
  return out;
}

/// Dependency names [package]'s pubspec declares with a `path:` key.
Set<String> _declaredPathDependencies(Directory package) {
  final keyPattern = RegExp(r'^(\s+)([A-Za-z0-9_]+):\s*$');
  final declared = <String>{};
  String? openKey;
  var openIndent = 0;
  for (final raw in File('${package.path}/pubspec.yaml').readAsLinesSync()) {
    final line = raw.split('#').first;
    if (line.trim().isEmpty) continue;
    final indent = line.length - line.trimLeft().length;
    if (openKey != null) {
      if (indent > openIndent) {
        if (line.trimLeft().startsWith('path:')) declared.add(openKey);
        continue;
      }
      openKey = null;
    }
    if (keyPattern.firstMatch(line) case final m?) {
      openKey = m.group(2);
      openIndent = m.group(1)!.length;
    }
  }
  return declared;
}

/// Chain dependencies [package] declares with a version constraint.
Map<String, String> _declaredChainConstraints(Directory package) {
  final sectionPattern = RegExp(r'^([A-Za-z_]+):');
  final depPattern = RegExp(r'^  ([A-Za-z0-9_]+):\s*(.*)$');
  final declared = <String, String>{};
  String? section;
  for (final line in File('${package.path}/pubspec.yaml').readAsLinesSync()) {
    if (sectionPattern.firstMatch(line) case final m?) {
      section = m.group(1);
      continue;
    }
    if (section != 'dependencies' && section != 'dev_dependencies') continue;
    final m = depPattern.firstMatch(line);
    if (m == null || !_chainPackages.contains(m.group(1))) continue;
    final constraint = m
        .group(2)!
        .split('#')
        .first
        .trim()
        .replaceAll('"', '')
        .replaceAll("'", '');
    if (constraint.isEmpty) continue; // a `path:` block follows
    declared[m.group(1)!] = constraint;
  }
  return declared;
}

String? _lowerBound(String constraint) {
  final c = constraint.trim();
  final caret = RegExp(r'^\^(\S+)').firstMatch(c);
  if (caret != null) return caret.group(1);
  final atLeast = RegExp(r'>=?\s*([0-9][^\s<]*)').firstMatch(c);
  if (atLeast != null) return atLeast.group(1);
  if (RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+').hasMatch(c)) return c;
  return null;
}

/// A sample or example — something a user copies — rather than a library.
bool _isCopySurface(String rel) {
  final segments = rel.split('/');
  return segments.first == 'tom_reflection_samples' ||
      segments.contains('example') ||
      segments.contains('examples');
}

void main() {
  final root = _repoRoot();

  group('SCC45 (reflection): resolutions match declarations', () {
    var cachedPackages = 0;

    setUpAll(() {
      final cache = _hostedCache;
      final byPackage = <String, int>{};
      if (cache.existsSync()) {
        for (final entry in cache.listSync().whereType<Directory>()) {
          final dir = entry.path.split(Platform.pathSeparator).last;
          if (!dir.startsWith(_ownedPrefix)) continue;
          final dash = dir.lastIndexOf('-');
          if (dash <= 0) continue;
          byPackage.update(
            dir.substring(0, dash),
            (n) => n + 1,
            ifAbsent: () => 1,
          );
        }
      }
      cachedPackages = byPackage.length;
      // Printed on every run: a pass is a statement about THIS machine's cache,
      // and the number is what makes a green interpretable.
      // ignore: avoid_print
      print(
        '[SCC45] pub-cache sensitivity: '
        '${byPackage.values.fold(0, (a, b) => a + b)} tom_* version '
        'directories across $cachedPackages packages, '
        '${byPackage.values.where((n) => n > 1).length} holding more than '
        'one version.',
      );
    });

    bool canDiscriminate(String caseName) {
      if (cachedPackages >= _minimumCachedPackages) return true;
      markTestSkipped(
        '$caseName cannot answer on this machine: its pub cache '
        'holds $cachedPackages distinct tom_* package(s), below the '
        '$_minimumCachedPackages needed to tell a frozen lock from a current '
        'one. A pass here would be indistinguishable from a clean repo.',
      );
      return false;
    }

    test('F-SCC45-1: no undeclared path resolution', () {
      if (root == null) {
        markTestSkipped('reflection repo root not reachable — nothing to check');
        return;
      }
      final offenders = <String>[];
      for (final package in _packagesUnder(root)) {
        final declared = _declaredPathDependencies(package);
        for (final res in _lockedTomPackages(package)) {
          // DIRECT only — a divergence from the d4rt model, as in the ai_build
          // copy. The samples and build examples declare `tom_reflector` by
          // path, which path-links `tom_reflector_model`, so their locks
          // resolve that from path while naming none of it. That is
          // legitimate: a transitive source is decided by the dependency that
          // declares it. DGUC10's defect — a declaration dropped while the lock
          // keeps resolving the path — is always a DIRECT dependency.
          if (!res.isDirect) continue;
          if (res.source == 'path' && !declared.contains(res.name)) {
            offenders.add(
              '${_relativeTo(root, package)} resolves ${res.name} '
              'from path (${res.version}) but declares no path dependency',
            );
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            'These test against a local working tree while their '
            'pubspec advertises a published version. Run `pub get` in each; '
            'pub discards a path resolution the pubspec no longer declares.\n'
            '${offenders.join('\n')}',
      );
    });

    test('F-SCC45-2: no lock is behind a version already in the pub cache', () {
      if (root == null) {
        markTestSkipped('reflection repo root not reachable — nothing to check');
        return;
      }
      if (!canDiscriminate('F-SCC45-2')) return;
      final offenders = _staleLocks(root, _frozenLockExceptions);
      expect(
        offenders,
        isEmpty,
        reason:
            '`pub get` is lock-preserving, so these locks were passed '
            'over by a resolution that had the newer version on hand.\n'
            'REMEDY: `dart pub upgrade` (or `flutter pub upgrade`) in each '
            'package, AND in every nested sample or fixture under it; then '
            'run the suite. If an upgrade does NOT move a version, the cause '
            'is the other one — a constraint holding it, or unpublished work '
            'in the sibling working tree — and the fix is to raise or '
            'publish, not to re-resolve.\n${offenders.join('\n')}\n'
            '${_lockRepairLines([root])}',
      );
    });

    test('F-SCC45-3: every exception is still load-bearing', () {
      if (root == null) {
        markTestSkipped('reflection repo root not reachable — nothing to check');
        return;
      }
      // Measured with NO exceptions applied: the question is which packages
      // are still frozen, and the exception list would hide exactly those.
      final stillFrozen = _staleLocks(
        root,
        const {},
      ).map((lock) => lock.package.split('/').first).toSet();
      final obsolete = _frozenLockExceptions.keys.toSet().difference(
        stillFrozen,
      );
      expect(
        obsolete,
        isEmpty,
        reason:
            'Exempted but no longer frozen — the exemption now grants '
            'only the right to freeze again unnoticed. Delete: '
            '${obsolete.join(', ')}',
      );
    });

    test('F-SCC45-4: no sample or example declares a chain floor below a '
        'version already in the pub cache', () {
      if (root == null) {
        markTestSkipped('reflection repo root not reachable — nothing to check');
        return;
      }
      if (!canDiscriminate('F-SCC45-4')) return;

      final surfaces = _packagesUnder(
        root,
        locked: false,
      ).where((p) => _isCopySurface(_relativeTo(root, p))).toList();
      // Guards the guard: a discovery or parser that silently reads nothing
      // reports every sample clean.
      expect(
        surfaces.length,
        greaterThanOrEqualTo(4),
        reason: 'the sample discovery found too little to be trusted',
      );
      final introduction = surfaces.firstWhere(
        (p) => _relativeTo(
          root,
          p,
        ).endsWith('tom_reflection_samples/reflection_introduction_sample'),
      );
      expect(
        _declaredChainConstraints(introduction),
        contains('tom_reflection'),
        reason: 'the pubspec scan read no constraint where one is declared',
      );

      final offenders = <String>[];
      for (final package in surfaces) {
        for (final MapEntry(key: name, value: constraint)
            in _declaredChainConstraints(package).entries) {
          final floor = _lowerBound(constraint);
          final newest = _newestCachedVersion(name);
          final rel = _relativeTo(root, package);
          if (floor == null) {
            offenders.add(
              '$rel declares $name "$constraint", which has no '
              'floor at all',
            );
          } else if (newest != null && _compareVersions(floor, newest) < 0) {
            offenders.add(
              '$rel declares $name "$constraint" while $newest is '
              'already in the pub cache',
            );
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            'A sample is what a new project copies, so its floor should '
            'name the release it runs against — the current one. REMEDY: '
            'raise the floor, `dart pub upgrade` in the sample, and run it '
            '(`dart run bin/run_example.dart`). If it no longer works on the '
            'current release, that is the bug this guard exists to surface: '
            'fix the sample, do not lower the floor.\n${offenders.join('\n')}',
      );
    });

    test('F-SCC45-5: every held-back range still holds a lock back', () {
      if (root == null) {
        markTestSkipped('reflection repo root not reachable — nothing to check');
        return;
      }
      if (!canDiscriminate('F-SCC45-5')) return;
      // Measured with NO holds applied, for the reason F-SCC45-3 measures
      // without exceptions: the holds would hide exactly the locks asked about.
      final lagging = _staleLocks(
        root,
        _frozenLockExceptions,
        heldBack: const {},
      );
      final obsolete = [
        for (final entry in _heldBackVersions.entries)
          if (!lagging.any(
            (s) =>
                s.dependency == entry.key &&
                _compareVersions(s.cached, entry.value.from) >= 0,
          ))
            '${entry.key} >= ${entry.value.from} (owner ${entry.value.owner})',
      ];
      expect(
        obsolete,
        isEmpty,
        reason:
            'These holds no longer hold any lock back: every package now '
            'resolves the held-back range, so its constraint has been '
            'lifted. Delete the entries; a hold that outlives its reason '
            'hides the next real lag.\n${obsolete.join('\n')}',
      );
    });
  });
}

/// The end of the FL-2 failure (build_tom lockrep5, root guideline
/// `checks_and_scripts.md` § 3): a stale lock is a repair, not a todo.
String _lockRepairLines(Iterable<Directory> repositories) => [
  'A resolution the repair does not move is HELD: raise the constraint, or '
      'add a held-back entry naming the todo that lifts it.',
  for (final repository in repositories)
    'repair: buildkit :locks --upgrade --path ${repository.path}; '
        'do not file a todo',
].join('\n');
