import 'dart:io';

import '../domain/app_paths.dart';
import 'android_app_paths.dart';
import 'ios_app_paths.dart';
import 'ios_documents.dart';
import 'linux_app_paths.dart';

/// Picks the [AppPaths] of the running platform and creates its folders.
Future<AppPaths> createAppPaths({String? documents}) async {
  final AppPaths paths;
  if (Platform.isAndroid) {
    paths = await AndroidAppPaths.create();
  } else if (Platform.isLinux) {
    paths = LinuxAppPaths();
  } else if (Platform.isIOS) {
    paths = await IosAppPaths.create();
    await ensureDocumentsVisible(
      () async => documents ?? await iosDocumentsPath(),
    );
  } else {
    throw UnsupportedError('Unsupported platform: ${Platform.operatingSystem}');
  }
  await paths.ensureCreated();
  return paths;
}
