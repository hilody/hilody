import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/reading/lyrics_reading_provider.dart';
import '../../../../playback/state/waveform_providers.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'stored_data_row.dart';

/// Data and storage: what each kind of data takes and, for what the app can
/// make again, a way to clear it.
class DataSettingsPage extends ConsumerWidget {
  const DataSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
            StoredDataRow(
              data: ref.watch(waveformStorageProvider),
              leading: KIcons.seekBar,
              title: l.settingsDataWaveforms,
              description: l.settingsDataWaveformsDesc,
              clearLabel: l.settingsDataWaveformsClear,
              confirmTitle: l.settingsDataWaveformsTitle,
              confirmMessage: l.settingsDataWaveformsMessage,
              sizeInMessage: true,
            ),
            StoredDataRow(
              data: ref.watch(readingCacheProvider),
              leading: KIcons.readings,
              title: l.settingsDataReadings,
              description: l.settingsDataReadingsDesc,
              clearLabel: l.lyricsReadingClear,
              confirmTitle: l.lyricsReadingClearTitle,
              confirmMessage: l.settingsDataReadingsMessage,
              sizeInMessage: true,
            ),
          ],
        ),
      ],
    );
  }
}
