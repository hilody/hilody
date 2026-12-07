import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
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

/// Makes the style that is on screen reach the current Android window again.
///
/// The system bar style (colours, icon brightness) lives in the window of the
/// Activity, and `SystemChrome` sends a style only when it differs from the
/// one it remembers. Flutter drops that record on `detached`, yet a window
/// opened again while the audio service kept the engine alive was seen without
/// the style (Android 17 emulator), so the record is dropped again here, once
/// the new window is there.
///
/// This drops that record and schedules a frame; the render view then picks
/// the style from the layer tree (the page's own region wins over the root
/// one) and sends all of it. The same style on a window that already has it
/// changes nothing on screen. Any Android level; nothing elsewhere.
void resendOverlayStyle() {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  SystemChrome.handleAppLifecycleStateChanged(AppLifecycleState.detached);
  WidgetsBinding.instance.scheduleFrame();
}
