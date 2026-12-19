import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

import '../../rust/api/native_info.dart';
import '../../rust/frb_generated.dart';

/// The framework CocoaPods makes from `rust_builder/ios`. It has the name of
/// the pod; the bridge would look for one named after the crate.
const _iosFramework = 'rust_lib_hilody.framework/rust_lib_hilody';

Future<String>? _loadedVersions;

/// Loads the Rust library once per process and returns the versions of the
/// crates it links. Subsequent calls reuse the first successful load so a
/// startup retry never calls `RustLib.init` twice.
/// The only file outside `lib/src/rust/` that touches the generated bridge.
Future<String> loadNativeLibrary() {
  final existing = _loadedVersions;
  if (existing != null) return existing;
  final future = _initNativeLibrary();
  _loadedVersions = future;
  return future.catchError((Object error, StackTrace stackTrace) {
    if (identical(_loadedVersions, future)) _loadedVersions = null;
    Error.throwWithStackTrace(error, stackTrace);
  });
}

Future<String> _initNativeLibrary() async {
  await RustLib.init(
    externalLibrary: Platform.isIOS
        ? ExternalLibrary.open(_iosFramework)
        : null,
  );
  return nativeVersions();
}
