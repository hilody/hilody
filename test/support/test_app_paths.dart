import 'dart:io';

import 'package:kanaru/src/platform/domain/app_paths.dart';

/// [AppPaths] for tests, in one of two shapes:
/// - [TestAppPaths.under]: `root/data`, `root/cache`, `root/config`;
/// - [TestAppPaths.single]: the three folders are one directory.
// reuse-ok: test-fake: the shared fake
class TestAppPaths implements AppPaths {
  /// `root/data`, `root/cache`, `root/config`. The folders are created unless
  /// [create] is false (a root that must not exist, e.g. `/nonexistent`).
  TestAppPaths.under(Directory root, {bool create = true})
    : dataDir = Directory('${root.path}/data'),
      cacheDir = Directory('${root.path}/cache'),
      configDir = Directory('${root.path}/config') {
    if (create) {
      dataDir.createSync(recursive: true);
      cacheDir.createSync(recursive: true);
      configDir.createSync(recursive: true);
    }
  }

  /// [dir] is the data, cache and config folder at once. Nothing is created.
  TestAppPaths.single(Directory dir)
    : dataDir = dir,
      cacheDir = dir,
      configDir = dir;

  @override
  final Directory dataDir;
  @override
  final Directory cacheDir;
  @override
  final Directory configDir;
}
