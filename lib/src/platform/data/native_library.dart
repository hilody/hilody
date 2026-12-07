import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

import '../../rust/api/native_info.dart';
import '../../rust/frb_generated.dart';

/// The framework CocoaPods makes from `rust_builder/ios`. It has the name of
/// the pod; the bridge would look for one named after the crate.
const _iosFramework = 'rust_lib_kanaru.framework/rust_lib_kanaru';

/// Loads the Rust library and returns the versions of the crates it links.
/// The only file outside `lib/src/rust/` that touches the generated bridge.
Future<String> loadNativeLibrary() async {
  await RustLib.init(
    externalLibrary: Platform.isIOS
        ? ExternalLibrary.open(_iosFramework)
        : null,
  );
  return nativeVersions();
}
