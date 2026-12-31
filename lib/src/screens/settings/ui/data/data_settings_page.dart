import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/domain/stored_data.dart';
import '../../../../foundation/format/size_text.dart';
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

  /// The last size each row measured, by category id; null when unreadable.
  final _sizes = <String, int?>{};

  void _measured(StoredData data, int? bytes) =>
      setState(() => _sizes[data.id] = bytes);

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
    onMeasured: (bytes) => _measured(data, bytes),
    onCleared: () => setState(() => _revision++),
  );

  /// The sum of what could be read; one unreadable category leaves the others.
  String _total(AppLocalizations l, List<StoredData> all) {
    if (all.any((d) => !_sizes.containsKey(d.id))) {
      return l.settingsDataMeasuring;
    }
    final known = [for (final d in all) ?_sizes[d.id]];
    return known.isEmpty
        ? l.settingsDataUnknown
        : formatBytes(known.fold(0, (sum, b) => sum + b), l.localeName);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final waveforms = ref.watch(waveformStorageProvider);
    final lyrics = ref.watch(onlineLyricsStorageProvider);
    final translations = ref.watch(translationStorageProvider);
    final readings = ref.watch(readingCacheProvider);
    final logs = ref.watch(pluginLogStorageProvider);
    final library = ref.watch(libraryDataProvider);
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
              waveforms,
              icon: KIcons.seekBar,
              title: l.settingsDataWaveforms,
              description: l.settingsDataWaveformsDesc,
              clearLabel: l.settingsDataWaveformsClear,
              confirmTitle: l.settingsDataWaveformsTitle,
              confirmMessage: l.settingsDataWaveformsMessage,
            ),
            _cache(
              lyrics,
              icon: KIcons.lyrics,
              title: l.settingsDataLyrics,
              description: l.settingsDataLyricsDesc,
              clearLabel: l.settingsDataLyricsClear,
              confirmTitle: l.settingsDataLyricsTitle,
              confirmMessage: l.settingsDataLyricsMessage,
            ),
            _cache(
              translations,
              icon: KIcons.languages,
              title: l.settingsDataTranslations,
              description: l.settingsDataTranslationsDesc,
              clearLabel: l.settingsDataTranslationsClear,
              confirmTitle: l.settingsDataTranslationsTitle,
              confirmMessage: l.settingsDataTranslationsMessage,
            ),
            _cache(
              readings,
              icon: KIcons.readings,
              title: l.settingsDataReadings,
              description: l.settingsDataReadingsDesc,
              clearLabel: l.lyricsReadingClear,
              confirmTitle: l.lyricsReadingClearTitle,
              confirmMessage: l.settingsDataReadingsMessage,
            ),
            _cache(
              logs,
              icon: KIcons.pluginLogs,
              title: l.settingsDataLogs,
              description: l.settingsDataLogsDesc,
              clearLabel: l.settingsDataLogsClear,
              confirmTitle: l.settingsDataLogsTitle,
              confirmMessage: l.settingsDataLogsMessage,
            ),
          ],
        ),
        SetupSection(
          title: Text(l.settingsDataYoursSection),
          hint: l.settingsDataYoursHint,
          hintTooltip: l.settingsSectionHintTooltip(l.settingsDataYoursSection),
          children: [
            StoredDataRow.readOnly(
              data: library,
              leading: KIcons.dataStorage,
              title: l.settingsDataLibrary,
              description: l.settingsDataLibraryDesc,
              revision: _revision,
              onMeasured: (bytes) => _measured(library, bytes),
            ),
            SetupRowFrame(
              title: Text(l.settingsDataTotal),
              titleStyle: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
              subtitle: Text(l.settingsDataEstimate),
              sharedTrailing: true,
              trailing: Text(
                _total(l, [
                  waveforms,
                  lyrics,
                  translations,
                  readings,
                  logs,
                  library,
                ]),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
