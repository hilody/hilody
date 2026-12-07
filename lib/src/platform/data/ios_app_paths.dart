import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/app_paths.dart';

/// App-private storage on iOS. Never `Documents`: the user sees and edits that
/// folder in the Files app, it only holds their music.
class IosAppPaths implements AppPaths {
  IosAppPaths({required Directory support, required this.cacheDir})
    : dataDir = Directory(p.join(support.path, 'data')),
      configDir = Directory(p.join(support.path, 'config'));

  static Future<IosAppPaths> create() async => IosAppPaths(
    support: await getApplicationSupportDirectory(),
    cacheDir: await getApplicationCacheDirectory(),
  );

  @override
  final Directory dataDir;
  @override
  final Directory cacheDir;
  @override
  final Directory configDir;
}
