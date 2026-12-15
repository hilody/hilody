import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/scan/read_rules.dart';
import '../../../../library/domain/scan/split_rules_file.dart';

/// Preview computation for importing [file] into [scope] under [mode].
({
  SplitRuleMergeResult? separators,
  SplitRuleMergeResult? keepWhole,
  int added,
  int existing,
  int dropped,
  int total,
  List<String> singleCharWarnings,
})
computeSplitImportPreview({
  required SplitRulesScope scope,
  required SplitRulesFile file,
  required SplitImportMode mode,
  required List<String> currentSeparators,
  required List<String> currentKeepWhole,
}) {
  final rawSep = scope == SplitRulesScope.artist
      ? file.artistSeparators
      : file.genreSeparators;
  final rawKeep = scope == SplitRulesScope.artist
      ? file.artistKeepWhole
      : file.genreKeepWhole;

  final sepRes = rawSep == null
      ? null
      : mergeSplitRuleList(
          currentSeparators,
          rawSep.entries,
          mode: mode,
          maxEntries: maxSplitSeparators,
          preDropped: rawSep.dropped,
          checkSingleChar: true,
        );
  final keepRes = rawKeep == null
      ? null
      : mergeSplitRuleList(
          currentKeepWhole,
          rawKeep.entries,
          mode: mode,
          maxEntries: maxKeepWholeEntries,
          preDropped: rawKeep.dropped,
        );

  final added = (sepRes?.added ?? 0) + (keepRes?.added ?? 0);
  final existing = (sepRes?.existing ?? 0) + (keepRes?.existing ?? 0);
  final dropped = (sepRes?.dropped ?? 0) + (keepRes?.dropped ?? 0);
  final total = (sepRes?.result.length ?? 0) + (keepRes?.result.length ?? 0);
  return (
    separators: sepRes,
    keepWhole: keepRes,
    added: added,
    existing: existing,
    dropped: dropped,
    total: total,
    singleCharWarnings: sepRes?.singleCharWarnings ?? const [],
  );
}

/// Shows the Merge / Replace dialog with a live preview; returns the chosen
/// [SplitImportMode] when the user taps Apply, or null on Cancel.
Future<SplitImportMode?> showSplitRulesImportDialog(
  BuildContext context, {
  required SplitRulesScope scope,
  required String fileName,
  required SplitRulesFile file,
  required List<String> currentSeparators,
  required List<String> currentKeepWhole,
}) => showDialog<SplitImportMode>(
  context: context,
  builder: (_) => _SplitRulesImportDialog(
    scope: scope,
    fileName: fileName,
    file: file,
    currentSeparators: currentSeparators,
    currentKeepWhole: currentKeepWhole,
  ),
);

class _SplitRulesImportDialog extends StatefulWidget {
  const _SplitRulesImportDialog({
    required this.scope,
    required this.fileName,
    required this.file,
    required this.currentSeparators,
    required this.currentKeepWhole,
  });

  final SplitRulesScope scope;
  final String fileName;
  final SplitRulesFile file;
  final List<String> currentSeparators;
  final List<String> currentKeepWhole;

  @override
  State<_SplitRulesImportDialog> createState() =>
      _SplitRulesImportDialogState();
}

class _SplitRulesImportDialogState extends State<_SplitRulesImportDialog> {
  SplitImportMode _mode = SplitImportMode.merge;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final preview = computeSplitImportPreview(
      scope: widget.scope,
      file: widget.file,
      mode: _mode,
      currentSeparators: widget.currentSeparators,
      currentKeepWhole: widget.currentKeepWhole,
    );
    final title = widget.scope == SplitRulesScope.artist
        ? l10n.settingsSplitImportArtistTitle
        : l10n.settingsSplitImportGenreTitle;
    final summary = _mode == SplitImportMode.merge
        ? l10n.settingsSplitImportPreviewMerge(
            preview.added,
            preview.existing,
            preview.dropped,
          )
        : l10n.settingsSplitImportPreviewReplace(
            preview.total,
            preview.dropped,
          );

    return AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.settingsSplitImportFile(widget.fileName),
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const KGap(KSpace.x3),
              SelectionRow(
                title: Text(l10n.settingsSplitImportMerge),
                subtitle: Text(l10n.settingsSplitImportMergeDesc),
                selected: _mode == SplitImportMode.merge,
                onTap: () => setState(() => _mode = SplitImportMode.merge),
              ),
              SelectionRow(
                title: Text(l10n.settingsSplitImportReplace),
                subtitle: Text(l10n.settingsSplitImportReplaceDesc),
                selected: _mode == SplitImportMode.replace,
                onTap: () => setState(() => _mode = SplitImportMode.replace),
              ),
              const KGap(KSpace.x3),
              Material(
                color: scheme.surfaceContainerLow,
                shape: KShape.of(KRadius.md),
                child: Padding(
                  padding: const EdgeInsets.all(KSpace.x3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        summary,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const KGap(KSpace.x1),
                      Text(
                        l10n.settingsSplitImportLimitsNote,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (preview.singleCharWarnings.isNotEmpty) ...[
                        const KGap(KSpace.x2),
                        Text(
                          l10n.settingsSplitImportSingleCharWarning(
                            preview.singleCharWarnings.join(', '),
                          ),
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.scanSetupSheetCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_mode),
          child: Text(l10n.settingsSplitImportApply),
        ),
      ],
    );
  }
}
