import 'package:logging/logging.dart';

import '../../platform/domain/app_paths.dart';
import '../../platform/domain/setting.dart';
import '../../platform/domain/settings_store.dart';
import '../domain/app_font.dart';
import '../domain/builtin_fonts.dart';
import '../domain/font_setting.dart';
import 'font_registrar.dart';
import 'font_storage.dart';

final _log = Logger('startup_font');

/// The font id the app should start with. Built-in fonts are used as is;
/// catalog and custom fonts must be on disk and load into the engine. Any
/// failure (unknown id, missing files, load error) gives [defaultFontId].
/// Never throws.
Future<String> resolveStartupFont({
  required String fontId,
  required FontStorage storage,
  required FontRegistrar registrar,
}) async {
  try {
    if (!isValidFontId(fontId)) return defaultFontId;
    final font = appFontFor(fontId);
    if (font.id != fontId) return defaultFontId;
    await registrar.ensureLoaded(font, storage);
    return font.id;
  } on Object catch (e, st) {
    _log.warning('Startup font "$fontId" unusable, using the default', e, st);
    return defaultFontId;
  }
}

/// Runs before the first frame: repairs leftovers of an interrupted install,
/// loads the stored font and rewrites the setting when it was unusable so the
/// settings page shows the truth. Returns the id in use. Never throws.
Future<String> prepareStartupFont({
  required AppPaths paths,
  required SettingsStore settings,
  required FontRegistrar registrar,
  FontStorage? storage,
}) async {
  try {
    final store = storage ?? FontStorage(paths);
    store.repairTmpLeftovers();
    final raw = settings.read(fontSetting.key);
    var stored = defaultFontId;
    if (raw != null) {
      try {
        // reuse-ok: settings-decode: compares the raw stored value
        stored = fontSetting.decode(raw);
      } on FormatException catch (e) {
        _log.warning('Stored font is invalid, using the default: $e');
      }
    }
    final id = await resolveStartupFont(
      fontId: stored,
      storage: store,
      registrar: registrar,
    );
    if (raw != null && raw != id) {
      try {
        await writeSetting(settings, fontSetting, id);
      } on Object catch (e, st) {
        _log.warning('Could not rewrite the font setting', e, st);
      }
    }
    return id;
  } on Object catch (e, st) {
    _log.warning('Startup font failed, using the default', e, st);
    return defaultFontId;
  }
}
