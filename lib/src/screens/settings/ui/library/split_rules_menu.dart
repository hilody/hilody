import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/result.dart';
import '../../../../library/domain/scan/read_rules.dart';
import '../../../../library/domain/scan/split_rules_file.dart';
import '../../../../library/state/scan/read_rules_settings.dart';
import '../../../../library/state/scan/split_rules_editor.dart';
import '../../../../platform/domain/document_picker.dart';
import '../../../../platform/state/document_picker_provider.dart';
import 'split_rules_import_dialog.dart';

final _log = Logger('settings.library');

/// Opens the ⋮ overflow menu on Split artists / Split genres: Export, Import,
/// Restore deleted defaults, and Clear all.
Future<void> showSplitRulesMenu(
  BuildContext context, {
  required SplitRulesScope scope,
  required bool viaKeyboard,
}) {
  final l10n = AppLocalizations.of(context);
  final root = Navigator.of(context, rootNavigator: true).context;
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(root);
  return showKLayeredMenu(
    context,
    viaKeyboard: viaKeyboard,
    root: KMenuPage(
      groups: [
        [
          KMenuRow(
            title: l10n.settingsSplitMenuExport,
            subtitle: l10n.settingsSplitMenuExportDesc,
            icon: KIcons.fileExport,
            onTap: () => unawaited(
              _exportRules(root, container, messenger, l10n, scope),
            ),
          ),
          KMenuRow(
            title: l10n.settingsSplitMenuImport,
            subtitle: l10n.settingsSplitMenuImportDesc,
            icon: KIcons.fileImport,
            onTap: () => unawaited(
              _importRules(root, container, messenger, l10n, scope),
            ),
          ),
          KMenuRow(
            title: l10n.settingsSplitMenuRestoreDeleted,
            subtitle: l10n.settingsSplitMenuRestoreDeletedDesc,
            icon: KIcons.reset,
            onTap: () =>
                unawaited(_restoreDeleted(container, messenger, l10n, scope)),
          ),
        ],
        [
          KMenuRow(
            title: l10n.settingsSplitMenuClearAll,
            subtitle: l10n.settingsSplitMenuClearAllDesc,
            icon: KIcons.delete,
            danger: true,
            onTap: () =>
                unawaited(_clearAll(root, container, messenger, l10n, scope)),
          ),
        ],
      ],
    ),
  );
}

Future<void> _exportRules(
  BuildContext root,
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  SplitRulesScope scope,
) async {
  final picker = container.read(documentPickerProvider);
  final bytes = scope == SplitRulesScope.artist
      ? encodeSplitRulesBytes(
          artistSeparators: container.read(artistSeparatorsProvider),
          artistKeepWhole: container.read(artistKeepWholeProvider),
        )
      : encodeSplitRulesBytes(
          genreSeparators: container.read(genreSeparatorsProvider),
          genreKeepWhole: container.read(genreKeepWholeProvider),
        );
  try {
    final exportFn = picker.exportDocument;
    if (exportFn != null) {
      final savedName = await exportFn(splitRulesDefaultFileName, bytes);
      if (savedName != null) {
        showAppSnackBarOn(messenger, l10n.settingsSplitExported(savedName));
      }
      return;
    }
    final target = await picker.createDocument(
      suggestedName: splitRulesDefaultFileName,
      filter: jsonDocumentFilter(label: l10n.settingsSplitJsonFileTypes),
    );
    if (target == null) return;
    if (target.exists) {
      if (!root.mounted) return;
      final replace = await confirmAction(
        root,
        title: l10n.playlistM3uReplaceTitle(target.name),
        confirmLabel: l10n.m3uExportReplace,
        destructive: true,
      );
      if (!replace) return;
    }
    final written = await picker.write(target, bytes);
    switch (written) {
      case Ok():
        showAppSnackBarOn(messenger, l10n.settingsSplitExported(target.name));
      case Err():
        await picker.discard(target);
        showAppSnackBarOn(messenger, l10n.settingsSplitExportFailed);
    }
  } on DocumentPickerException catch (e, st) {
    if (e.failure == DocumentPickerFailure.busy) return;
    _log.warning('split rules export failed', e, st);
    showAppSnackBarOn(messenger, l10n.settingsSplitExportFailed);
  } on Object catch (e, st) {
    _log.severe('split rules export failed', e, st);
    showAppSnackBarOn(messenger, l10n.settingsSplitExportFailed);
  }
}

Future<void> _importRules(
  BuildContext root,
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  SplitRulesScope scope,
) async {
  final picker = container.read(documentPickerProvider);
  final filter = jsonDocumentFilter(label: l10n.settingsSplitJsonFileTypes);
  final PickedDocument? doc;
  try {
    doc = await picker.openDocument(filter);
  } on DocumentPickerException catch (e, st) {
    if (e.failure == DocumentPickerFailure.busy) return;
    _log.warning('split rules open dialog failed', e, st);
    showAppSnackBarOn(messenger, l10n.settingsSplitImportFailed);
    return;
  } on Object catch (e, st) {
    _log.severe('split rules open dialog failed', e, st);
    showAppSnackBarOn(messenger, l10n.settingsSplitImportFailed);
    return;
  }
  if (doc == null) return;
  if (!filter.matchesName(doc.name)) {
    showAppSnackBarOn(messenger, l10n.settingsSplitImportInvalid);
    return;
  }

  final readResult = await picker.read(doc, maxBytes: maxSplitRulesFileBytes);
  final bytes = switch (readResult) {
    Ok(:final value) => value,
    Err(error: DocumentError.tooLarge) => () {
      showAppSnackBarOn(messenger, l10n.settingsSplitImportTooLarge);
      return null;
    }(),
    Err() => () {
      showAppSnackBarOn(messenger, l10n.settingsSplitImportFailed);
      return null;
    }(),
  };
  if (bytes == null) return;

  final decoded = decodeSplitRulesBytes(bytes);
  final file = switch (decoded) {
    Ok(:final value) => value,
    Err() => () {
      showAppSnackBarOn(messenger, l10n.settingsSplitImportInvalid);
      return null;
    }(),
  };
  if (file == null) return;

  if (!file.hasScope(scope)) {
    showAppSnackBarOn(messenger, l10n.settingsSplitImportEmptySection);
    return;
  }

  final currentSep = scope == SplitRulesScope.artist
      ? container.read(artistSeparatorsProvider)
      : container.read(genreSeparatorsProvider);
  final currentKeep = scope == SplitRulesScope.artist
      ? container.read(artistKeepWholeProvider)
      : container.read(genreKeepWholeProvider);

  if (!root.mounted) return;
  final mode = await showSplitRulesImportDialog(
    root,
    scope: scope,
    fileName: doc.name,
    file: file,
    currentSeparators: currentSep,
    currentKeepWhole: currentKeep,
  );
  if (mode == null) return;

  final preview = computeSplitImportPreview(
    scope: scope,
    file: file,
    mode: mode,
    currentSeparators: currentSep,
    currentKeepWhole: currentKeep,
  );
  final patch = scope == SplitRulesScope.artist
      ? SplitRulesPatch(
          artistSeparators: preview.separators?.result,
          artistKeepWhole: preview.keepWhole?.result,
        )
      : SplitRulesPatch(
          genreSeparators: preview.separators?.result,
          genreKeepWhole: preview.keepWhole?.result,
        );
  await container.read(splitRulesEditorProvider).apply(patch);
  showAppSnackBarOn(messenger, l10n.settingsSplitImported);
}

Future<void> _restoreDeleted(
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  SplitRulesScope scope,
) async {
  final currentSep = scope == SplitRulesScope.artist
      ? container.read(artistSeparatorsProvider)
      : container.read(genreSeparatorsProvider);
  final currentKeep = scope == SplitRulesScope.artist
      ? container.read(artistKeepWholeProvider)
      : container.read(genreKeepWholeProvider);
  final defaultSep = scope == SplitRulesScope.artist
      ? defaultArtistSeparators
      : defaultGenreSeparators;
  final defaultKeep = scope == SplitRulesScope.artist
      ? defaultArtistKeepWhole
      : defaultGenreKeepWhole;

  final sepRes = restoreDeletedDefaults(
    currentSep,
    defaultSep,
    maxEntries: maxSplitSeparators,
  );
  final keepRes = restoreDeletedDefaults(
    currentKeep,
    defaultKeep,
    maxEntries: maxKeepWholeEntries,
  );
  final restored = sepRes.restored + keepRes.restored;
  if (restored == 0) {
    showAppSnackBarOn(messenger, l10n.settingsSplitNoDeletedDefaults);
    return;
  }
  final patch = scope == SplitRulesScope.artist
      ? SplitRulesPatch(
          artistSeparators: sepRes.restored > 0 ? sepRes.result : null,
          artistKeepWhole: keepRes.restored > 0 ? keepRes.result : null,
        )
      : SplitRulesPatch(
          genreSeparators: sepRes.restored > 0 ? sepRes.result : null,
          genreKeepWhole: keepRes.restored > 0 ? keepRes.result : null,
        );
  await container.read(splitRulesEditorProvider).apply(patch);
  showAppSnackBarOn(messenger, l10n.settingsSplitRestoredDeleted(restored));
}

Future<void> _clearAll(
  BuildContext root,
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  SplitRulesScope scope,
) async {
  final ok = await confirmAction(
    root,
    title: scope == SplitRulesScope.artist
        ? l10n.settingsSplitClearArtistTitle
        : l10n.settingsSplitClearGenreTitle,
    message: scope == SplitRulesScope.artist
        ? l10n.settingsSplitClearArtistBody
        : l10n.settingsSplitClearGenreBody,
    confirmLabel: l10n.settingsSplitClearConfirm,
    destructive: true,
  );
  if (!ok) return;

  final editor = container.read(splitRulesEditorProvider);
  final patch = scope == SplitRulesScope.artist
      ? const SplitRulesPatch(
          artistSeparators: <String>[],
          artistKeepWhole: <String>[],
        )
      : const SplitRulesPatch(
          genreSeparators: <String>[],
          genreKeepWhole: <String>[],
        );
  // Defer rescan until the Undo snack bar closes without Undo being tapped.
  await editor.apply(patch, rescan: false);
  if (!messenger.mounted) {
    editor.triggerRescan();
    return;
  }
  showAppSnackBarOn(
    messenger,
    l10n.settingsSplitCleared,
    actionLabel: l10n.settingsSplitUndo,
    onAction: () => unawaited(editor.undo(rescan: false)),
    onClosedWithoutAction: editor.triggerRescan,
  );
}
