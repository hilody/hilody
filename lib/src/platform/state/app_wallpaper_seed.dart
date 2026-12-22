import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../domain/setting.dart';
import '../domain/system_accent.dart';
import 'settings_providers.dart';

final _log = Logger('AppWallpaperSeed');

/// The last known system wallpaper colour (opaque ARGB); null = none. Stored
/// so a launch has it at the first frame, before the platform has answered.
/// Internal: the shell keeps it in step with the platform.
final Setting<int?> appWallpaperSeedSetting = Setting<int?>(
  'app.wallpaperSeed',
  null,
  decode: (json) => json == null ? null : decodeOpaqueArgb(json),
  encode: (v) => v,
);

final appWallpaperSeedProvider = settingNotifierProvider(
  appWallpaperSeedSetting,
);

/// Keeps the stored colour in step with the platform: an available colour is
/// stored, an unavailable one clears it, pending (also a transient error)
/// changes nothing. Nothing is written when the stored value is already right.
void syncAppWallpaperSeed(WidgetRef ref, SystemAccentState value) {
  final int? target;
  switch (value) {
    case SystemAccentPending():
      return;
    case SystemAccentAvailable(:final argb):
      target = argb;
    case SystemAccentUnavailable():
      target = null;
  }
  if (ref.read(appWallpaperSeedProvider) == target) return;
  ref.read(appWallpaperSeedProvider.notifier).set(target).catchError((
    Object e,
    StackTrace st,
  ) {
    _log.warning('could not store the wallpaper seed: $e', e, st);
  });
}
