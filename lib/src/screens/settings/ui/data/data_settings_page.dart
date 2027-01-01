import 'dart:async';

import '../../../../foundation/undo_break.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../backup/state/backup_pending_provider.dart';
import '../../../../backup/state/backup_work_provider.dart';
import '../../../../foundation/domain/stored_data.dart';
import '../../../../foundation/format/size_text.dart';
import '../../../../library/domain/library_tabs.dart';
import '../../../../library/domain/scan_status.dart';
import '../../../../library/state/cover_storage_providers.dart';
import '../../../../library/state/custom_cover_providers.dart';
import '../../../../library/state/library_tabs_providers.dart';
import '../../../../library/state/scan_providers.dart';
import '../../../../lyrics/state/lyrics_storage_providers.dart';
import '../../../../lyrics/state/reading/lyrics_reading_provider.dart';
import '../../../../online/state/online_cover_providers.dart';
import '../../../../playback/state/stream_store_provider.dart';
import '../../../../playback/state/waveform_providers.dart';
import '../../../../plugins/state/plugin_services_provider.dart';
import '../../../../text/state/text_providers.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'import/pick_backup.dart';
import 'stored_data_row.dart';
import 'stream_cache_section.dart';
import 'unreadable_files_page.dart';

/// Data and storage: what each kind of data takes and, for what the app can
/// make again, a way to clear it.
class DataSettingsPage extends ConsumerStatefulWidget {
  const DataSettingsPage({super.key});

  @override
  ConsumerState<DataSettingsPage> createState() => _DataSettingsPageState();
}

class _DataSettingsPageState extends ConsumerState<DataSettingsPage> {
  /// Grows for a row, by category id, when another row's clear changed it.
  final _revisions = <String, int>{};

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
    List<StoredData> alsoChanges = const [],
    bool locked = false,
    bool destructive = false,
    String? keptDescription,
  }) => StoredDataRow(
    data: data,
    locked: locked,
    destructive: destructive,
    leading: icon,
    title: title,
    description: description,
    keptDescription: keptDescription,
    clearLabel: clearLabel,
    confirmTitle: confirmTitle,
    confirmMessage: confirmMessage,
    sizeInMessage: true,
    revision: _revisions[data.id] ?? 0,
    onMeasured: (bytes) => _measured(data, bytes),
    // The row measures itself again.
    onCleared: () => setState(() {
      for (final other in alsoChanges) {
        _revisions[other.id] = (_revisions[other.id] ?? 0) + 1;
      }
    }),
  );

  Future<void> _dropPending(int count) async {
    final l = AppLocalizations.of(context);
    final drop = ref.read(dropBackupPendingProvider);
    final confirmed =
        undoBreak == 13 ||
        await confirmAction(
          context,
          title: l.settingsImportPendingDropTitle(count),
          message: l.settingsImportPendingDropMessage,
          confirmLabel: l.settingsImportPendingDrop,
          destructive: true,
        );
    if (!confirmed) return;
    try {
      await drop();
    } on Object catch (e, stack) {
      Logger('backup.pending').warning('drop: ${e.runtimeType}', null, stack);
      if (mounted && undoBreak != 28) {
        showAppSnackBar(context, l.libraryActionFailed);
      }
      return;
    }
    if (!mounted) return;
    showAppSnackBar(context, l.settingsImportPendingDropped);
  }

  /// The database without [caches], which have rows of their own.
  ({bool pending, int? bytes}) _withoutCaches(
    int used,
    List<StoredData> caches,
  ) {
    if (caches.any((d) => !_sizes.containsKey(d.id))) {
      return (pending: true, bytes: null);
    }
    var bytes = used;
    for (final cache in caches) {
      final size = _sizes[cache.id];
      if (size == null) return (pending: false, bytes: null);
      bytes -= size;
    }
    return (pending: false, bytes: bytes < 0 ? 0 : bytes);
  }

  /// The sum of what could be read; one unreadable category leaves the others.
  /// A readable [database] already holds [inDatabase].
  String _total(
    AppLocalizations l, {
    required StoredData database,
    required List<StoredData> inDatabase,
    required List<StoredData> files,
  }) {
    final all = [database, ...inDatabase, ...files];
    if (all.any((d) => !_sizes.containsKey(d.id))) {
      return l.settingsDataMeasuring;
    }
    final counted = _sizes[database.id] == null ? all : [database, ...files];
    final known = [for (final d in counted) ?_sizes[d.id]];
    return known.isEmpty
        ? l.settingsDataUnknown
        : formatBytes(known.fold(0, (sum, b) => sum + b), l.localeName);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final pending = ref.watch(backupPendingCountProvider).value ?? 0;
    // Discarding while plays are still being written would keep those without
    // their song lines.
    final importing = ref.watch(backupWorkProvider) == BackupWork.import;
    final discard = importing && undoBreak != 19
        ? null
        : () => unawaited(_dropPending(pending));
    final covers = ref.watch(extractedCoverStorageProvider);
    // Both watched, so neither is first listened to halfway.
    final status = ref.watch(scanStatusProvider).value;
    final scanning =
        ref.watch(coverExtractingProvider) || status is ScanRunning;
    final onlineCovers = ref.watch(onlineCoverStorageProvider);
    final customCovers = ref.watch(customCoverStorageProvider);
    final dictionaries = ref.watch(hasDictionaryProvider)
        ? ref.watch(dictionaryStorageProvider)
        : null;
    final waveforms = ref.watch(waveformStorageProvider);
    final lyrics = ref.watch(onlineLyricsStorageProvider);
    final translations = ref.watch(translationStorageProvider);
    final readings = ref.watch(readingCacheProvider);
    final logs = ref.watch(pluginLogStorageProvider);
    final database = ref.watch(databaseUsageProvider);
    final stream = ref.watch(streamCacheStorageProvider);
    final inDatabase = [lyrics, translations, readings];
    final offlineTab = ref
        .watch(visibleLibraryTabsProvider)
        .contains(LibraryTab.offline);
    return SettingsScaffold(
      title: l.settingsRootData,
      parentPath: SettingsPaths.root,
      // Every row measures itself when built.
      buildAll: true,
      children: [
        SetupSection(
          title: Text(l.settingsBackupSection),
          children: [
            MergeSemantics(
              child: Semantics(
                button: true,
                child: SetupRowFrame(
                  leading: const Icon(KIcons.fileExport),
                  title: Text(l.settingsBackupExport),
                  subtitle: Text(l.settingsBackupExportDesc),
                  trailing: const Icon(KIcons.chevronRight),
                  onTap: () => context.push(SettingsPaths.dataExport),
                ),
              ),
            ),
            MergeSemantics(
              child: Semantics(
                button: true,
                child: SetupRowFrame(
                  leading: const Icon(KIcons.fileImport),
                  title: Text(l.settingsImport),
                  subtitle: Text(l.settingsImportDesc),
                  trailing: const Icon(KIcons.chevronRight),
                  onTap: () => openBackupImport(context, ref),
                ),
              ),
            ),
            if (pending > 0)
              SetupRowFrame(
                leading: const Icon(KIcons.clock),
                title: Text(l.settingsImportPending(pending)),
                subtitle: Text(l.settingsImportPendingDesc),
                trailing: Semantics(
                  label: l.settingsImportPendingDropLabel,
                  button: true,
                  enabled: !importing,
                  excludeSemantics: true,
                  onTap: discard,
                  child: FilledButton.tonal(
                    onPressed: discard,
                    child: Text(l.settingsImportPendingDrop),
                  ),
                ),
              ),
          ],
        ),
        StreamCacheSection(onMeasured: (bytes) => _measured(stream, bytes)),
        SetupSection(
          title: Text(l.settingsDataCacheSection),
          hint: l.settingsDataCacheHint,
          hintTooltip: l.settingsSectionHintTooltip(l.settingsDataCacheSection),
          children: [
            _cache(
              covers,
              icon: KIcons.image,
              title: l.settingsDataCovers,
              description: scanning
                  ? l.settingsDataCoversScanning
                  : l.settingsDataCoversDesc,
              locked: scanning,
              clearLabel: l.settingsDataCoversClear,
              confirmTitle: l.settingsDataCoversTitle,
              confirmMessage: l.settingsDataCoversMessage,
            ),
            _cache(
              onlineCovers,
              icon: KIcons.online,
              title: l.settingsDataOnlineCovers,
              description: l.settingsDataOnlineCoversDesc,
              keptDescription: l.settingsDataOnlineCoversKept,
              clearLabel: l.settingsDataOnlineCoversClear,
              confirmTitle: l.settingsDataOnlineCoversTitle,
              confirmMessage: l.settingsDataOnlineCoversMessage,
            ),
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
              // Its rows also hold transliterations.
              alsoChanges: [readings, database],
            ),
            _cache(
              translations,
              icon: KIcons.languages,
              title: l.settingsDataTranslations,
              description: l.settingsDataTranslationsDesc,
              clearLabel: l.settingsDataTranslationsClear,
              confirmTitle: l.settingsDataTranslationsTitle,
              confirmMessage: l.settingsDataTranslationsMessage,
              alsoChanges: [database],
            ),
            _cache(
              readings,
              icon: KIcons.readings,
              title: l.settingsDataReadings,
              description: l.settingsDataReadingsDesc,
              clearLabel: l.lyricsReadingClear,
              confirmTitle: l.lyricsReadingClearTitle,
              confirmMessage: l.settingsDataReadingsMessage,
              alsoChanges: [database],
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
            // Last, so a row that comes and goes moves no other.
            if (dictionaries != null)
              _cache(
                dictionaries,
                icon: KIcons.dictionary,
                title: l.settingsDataDictionaries,
                description: l.settingsDataDictionariesDesc,
                clearLabel: l.settingsDataDictionariesClear,
                confirmTitle: l.settingsDataDictionariesTitle,
                confirmMessage: l.settingsDataDictionariesMessage,
              ),
          ],
        ),
        SetupSection(
          title: Text(l.settingsDataYoursSection),
          hint: l.settingsDataYoursHint,
          hintTooltip: l.settingsSectionHintTooltip(l.settingsDataYoursSection),
          children: [
            _cache(
              customCovers,
              icon: KIcons.imageEdit,
              title: l.settingsDataCustomCovers,
              description: l.settingsDataCustomCoversDesc,
              clearLabel: l.settingsDataCustomCoversClear,
              confirmTitle: l.settingsDataCustomCoversTitle,
              confirmMessage: l.settingsDataCustomCoversMessage,
              destructive: true,
            ),
            StoredDataRow.readOnly(
              data: database,
              leading: KIcons.dataStorage,
              title: l.settingsDataLibrary,
              description: l.settingsDataLibraryDesc,
              shown: (used) => _withoutCaches(used, inDatabase),
              revision: _revisions[database.id] ?? 0,
              onMeasured: (bytes) => _measured(database, bytes),
            ),
            SetupRowFrame(
              title: Text(l.settingsDataTotal),
              titleStyle: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
              subtitle: Text(
                offlineTab
                    ? l.settingsDataEstimateOffline
                    : l.settingsDataEstimate,
              ),
              sharedTrailing: true,
              trailing: Text(
                _total(
                  l,
                  database: database,
                  inDatabase: inDatabase,
                  files: [
                    stream,
                    covers,
                    onlineCovers,
                    waveforms,
                    logs,
                    customCovers,
                    ?dictionaries,
                  ],
                ),
              ),
            ),
          ],
        ),
        const UnreadableFilesSection(),
      ],
    );
  }
}
