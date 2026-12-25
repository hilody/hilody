import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Where Settings › Library lives. The library module cannot import the
/// screens that own the route, so the location is repeated here.
const String librarySettingsLocation = '/settings/library';

/// Section id of "Thư mục nhạc" in `?section=`; the page registers it.
const String librarySettingsFoldersSection = 'folders';

/// Settings › Library scrolled to "Thư mục nhạc", pulsed once (the page reads
/// `?section=`).
const String librarySettingsFoldersLocation =
    '$librarySettingsLocation?section=$librarySettingsFoldersSection';

/// Section id of the block an extension adds for its local copies.
const String librarySettingsOfflineSection = 'offline';

/// Settings › Library scrolled to that block, pulsed once.
const String librarySettingsOfflineLocation =
    '$librarySettingsLocation?section=$librarySettingsOfflineSection';

/// Opens Settings › Library; with [folders] the page scrolls to "Thư mục
/// nhạc" and pulses it.
void openLibrarySettings(BuildContext context, {bool folders = false}) =>
    context.go(
      folders ? librarySettingsFoldersLocation : librarySettingsLocation,
    );
