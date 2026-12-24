import 'dart:io';

import 'hilody_bootstrap.dart';
import 'src/database/old_database_file.dart';
import 'src/extension/domain/local_copies.dart' show localCopiesDirName;
import 'src/library/data/custom_cover_store.dart' show customCoversDirName;
import 'src/platform/domain/app_paths.dart';
import 'src/platform/domain/setting.dart';
import 'src/platform/domain/settings_store.dart';
import 'src/playback/domain/playback_settings.dart';
import 'src/plugins/data/logs/plugin_run_log.dart' show pluginLogsDirName;

/// Folders of the data directory whose files only the database refers to.
const List<String> databaseCompanions = [
  customCoversDirName,
  'plugins',
  pluginLogsDirName,
  'skins',
  localCopiesDirName,
];

/// `bootstrap`'s `recoverDatabase` on iOS. The user cannot reach the database
/// file there, and deleting the app to get rid of it would delete their music
/// too. So the database of an older build is put aside and the music is scanned
/// again. Any other error is left alone (false).
Future<bool> recoverOldDatabase(
  Object error,
  AppPaths paths,
  SettingsStore settings,
) async {
  if (!isOldSchemaError(error)) return false;
  await setDatabaseAside(
    File('${paths.dataDir.path}/$databaseFileName'),
    companions: databaseCompanions,
  );
  // Both hold row ids, which start again at 1 in the new database.
  await writeSetting(settings, currentEntrySetting, null);
  await writeSetting(settings, playNextRunSetting, const <int>[]);
  return true;
}
