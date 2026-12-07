import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

final _log = Logger('EdgeToEdge');

/// First Android level where `SystemUiMode.edgeToEdge` takes effect. Below it
/// the system keeps its own navigation bar, so the app must not make its icons
/// or colour transparent there.
const int edgeToEdgeMinSdk = 29;

/// Decides once at startup whether the app draws under the Android system
/// navigation bar, and turns that mode on when it does.
///
/// True only on Android at [edgeToEdgeMinSdk] or later. Any failure (the SDK
/// level cannot be read, the mode cannot be set) is logged and answers false:
/// the navigation bar stays the system's, as before. [setMode] is injected for
/// tests.
Future<bool> resolveEdgeToEdge({
  required bool isAndroid,
  required Future<int> Function() sdkInt,
  Future<void> Function(SystemUiMode mode) setMode =
      SystemChrome.setEnabledSystemUIMode,
}) async {
  if (!isAndroid) return false;
  try {
    final level = await sdkInt();
    if (level < edgeToEdgeMinSdk) return false;
    await setMode(SystemUiMode.edgeToEdge);
    return true;
  } on Object catch (e, st) {
    _log.warning('edge-to-edge unavailable, keeping the system bar', e, st);
    return false;
  }
}
