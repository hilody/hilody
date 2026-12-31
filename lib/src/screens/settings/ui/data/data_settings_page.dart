import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/domain/stored_data.dart';
import '../../../../lyrics/state/lyrics_storage_providers.dart';
import '../../../../lyrics/state/reading/lyrics_reading_provider.dart';
import '../../../../playback/state/waveform_providers.dart';
import '../../../../plugins/state/plugin_services_provider.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'stored_data_row.dart';

/// Data and storage: what each kind of data takes and, for what the app can
/// make again, a way to clear it.
class DataSettingsPage extends ConsumerStatefulWidget {
  const DataSettingsPage({super.key});

  @override
  ConsumerState<DataSettingsPage> createState() => _DataSettingsPageState();
}

class _DataSettingsPageState extends ConsumerState<DataSettingsPage> {
  /// Grows with each clear: one clear can change another row's size.
  int _revision = 0;

  Widget _cache(
    StoredData data, {
    required IconData icon,
    required String title,
    required String description,
    required String clearLabel,
    required String confirmTitle,
    required String confirmMessage,
  }) => StoredDataRow(
    data: data,
    leading: icon,
    title: title,
    description: description,
    clearLabel: clearLabel,
    confirmTitle: confirmTitle,
    confirmMessage: confirmMessage,
    sizeInMessage: true,
    revision: _revision,
    onCleared: () => setState(() => _revision++),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SettingsScaffold(
      title: l.settingsRootData,
      parentPath: SettingsPaths.root,
      // Every row measures itself when built.
      buildAll: true,
      children: [
        SetupSection(
          title: Text(l.settingsDataCacheSection),
          hint: l.settingsDataCacheHint,
          hintTooltip: l.settingsSectionHintTooltip(l.settingsDataCacheSection),
          children: [
            _cache(
              ref.watch(waveformStorageProvider),
              icon: KIcons.seekBar,
              title: l.settingsDataWaveforms,
              description: l.settingsDataWaveformsDesc,
              clearLabel: l.settingsDataWaveformsClear,
              confirmTitle: l.settingsDataWaveformsTitle,
              confirmMessage: l.settingsDataWaveformsMessage,
            ),
            _cache(
              ref.watch(onlineLyricsStorageProvider),
              icon: KIcons.lyrics,
              title: l.settingsDataLyrics,
              description: l.settingsDataLyricsDesc,
              clearLabel: l.settingsDataLyricsClear,
              confirmTitle: l.settingsDataLyricsTitle,
              confirmMessage: l.settingsDataLyricsMessage,
            ),
            _cache(
              ref.watch(translationStorageProvider),
              icon: KIcons.languages,
              title: l.settingsDataTranslations,
              description: l.settingsDataTranslationsDesc,
              clearLabel: l.settingsDataTranslationsClear,
              confirmTitle: l.settingsDataTranslationsTitle,
              confirmMessage: l.settingsDataTranslationsMessage,
            ),
            _cache(
              ref.watch(readingCacheProvider),
              icon: KIcons.readings,
              title: l.settingsDataReadings,
              description: l.settingsDataReadingsDesc,
              clearLabel: l.lyricsReadingClear,
              confirmTitle: l.lyricsReadingClearTitle,
              confirmMessage: l.settingsDataReadingsMessage,
            ),
            _cache(
              ref.watch(pluginLogStorageProvider),
              icon: KIcons.pluginLogs,
              title: l.settingsDataLogs,
              description: l.settingsDataLogsDesc,
              clearLabel: l.settingsDataLogsClear,
              confirmTitle: l.settingsDataLogsTitle,
              confirmMessage: l.settingsDataLogsMessage,
            ),
          ],
        ),
      ],
    );
  }
}
