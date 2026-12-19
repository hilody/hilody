import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

import '../../rust/api/native_info.dart';
import '../../rust/frb_generated.dart';

/// The framework CocoaPods makes from `rust_builder/ios`. It has the name of
/// the pod; the bridge would look for one named after the crate.
const _iosFramework = 'rust_lib_hilody.framework/rust_lib_hilody';

/// Wraps a one-shot [load] initializer so repeated calls in the same process
/// (for example after resetting a refused database) reuse the first successful
/// result instead of re-initializing `RustLib`.
///
/// A failed attempt is not cached so a subsequent retry can try again.
Future<String> Function() onceNativeLoader(Future<String> Function() load) {
  Future<String>? pending;
  return () {
    final existing = pending;
    if (existing != null) return existing;
    final future = load();
    pending = future;
    return future.catchError((Object error, StackTrace stackTrace) {
      if (identical(pending, future)) pending = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
  };
}

final Future<String> Function() _loadNativeLibraryOnce = onceNativeLoader(
  _initNativeLibrary,
);

/// Loads the Rust library once per process and returns the versions of the
/// crates it links. Subsequent calls reuse the first successful load so a
/// startup retry never calls `RustLib.init` twice.
/// The only file outside `lib/src/rust/` that touches the generated bridge.
Future<String> loadNativeLibrary() => _loadNativeLibraryOnce();

Future<String> _initNativeLibrary() async {
  await RustLib.init(
    externalLibrary: Platform.isIOS
        ? ExternalLibrary.open(_iosFramework)
        : null,
  );
  return nativeVersions();
}
