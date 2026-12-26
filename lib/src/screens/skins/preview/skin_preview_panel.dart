import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/size_text.dart';
import '../../../playback/domain/seek_bar_style.dart';
import '../parts/skin_part_screen.dart';
import '../state/skin_preview_view_provider.dart';
import 'skin_warnings_sheet.dart';

/// Info, theme/waveform toggles, warnings row, and primary action buttons of
/// `SkinPreviewPage`.
class SkinPreviewPanel extends StatelessWidget {
  const SkinPreviewPanel({
    super.key,
    required this.data,
    required this.desktop,
    required this.waiting,
    required this.busyAction,
    required this.canInstall,
    required this.previewDark,
    required this.hasWaveform,
    required this.translated,
    required this.onTranslatedChanged,
    required this.onPreviewDarkChanged,
    required this.onHasWaveformChanged,
    required this.onInstallAndUse,
    required this.onUseInstalled,
    required this.onUpdateInstalled,
    this.showExport = false,
    this.canExport = false,
    this.onExportPreview,
  });

  final SkinPreviewViewData data;
  final bool desktop;
  final bool waiting;
  final bool busyAction;
  final bool canInstall;
  final bool previewDark;
  final bool hasWaveform;
  final bool translated;
  final ValueChanged<bool> onTranslatedChanged;
  final ValueChanged<bool> onPreviewDarkChanged;
  final ValueChanged<bool> onHasWaveformChanged;

  /// Both take the parts to choose.
  final ValueChanged<List<String>> onInstallAndUse;
  final void Function(String installId, String name, List<String> parts)
  onUseInstalled;
  final void Function(String installId, String name) onUpdateInstalled;
  final bool showExport;
  final bool canExport;
  final VoidCallback? onExportPreview;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final sideBySide = desktop || KPreviewSplitLayout.isSideBySideOf(context);
    final waveBased =
        data.draw != null && waveSeekBarStyles.contains(data.draw!.base);

    final metaParts = <String>[
      if (data.fileName != null)
        l10n.skinsPreviewFromFile(data.fileName!)
      else ...[
        if (data.author.isNotEmpty) data.author,
        if (data.version != null) l10n.skinsPreviewMetaVersion(data.version!),
      ],
      if (data.size != null) formatBytes(data.size!, l10n.localeName),
      if (data.externalRepoName != null)
        l10n.skinsFromRepo(data.externalRepoName!),
    ];

    final content = SingleChildScrollView(
      padding: sideBySide
          ? EdgeInsets.fromLTRB(
              KSpace.x6,
              0,
              KSpace.x6,
              KSpace.x6 + bottomInset,
            )
          : EdgeInsets.fromLTRB(
              KSpace.x6,
              KSpace.x4,
              KSpace.x6,
              KSpace.x6 + bottomInset,
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x3,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: KSpace.x1,
            children: [
              Text(
                data.name,
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (metaParts.isNotEmpty)
                Text(
                  metaParts.join(' · '),
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (data.description.isNotEmpty)
            Text(data.description, style: text.bodyMedium),
          if (data.warnings.isNotEmpty)
            SkinWarningsRow(warnings: data.warnings),
          if (!waiting && data.drawable)
            _controlsRow(
              context,
              l10n: l10n,
              waveBased: waveBased,
              sideBySide: sideBySide,
            ),
          if (data.set.isNotEmpty &&
              !data.wholeInUse &&
              data.partsInUse.contains(data.part))
            Text(
              skinPartScreen(data.part).inUseLine(l10n),
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          data.set.isEmpty || busyAction
              ? _actionButtons(l10n)
              : _setButtons(l10n),
          if (showExport)
            OutlinedButton.icon(
              icon: const Icon(KIcons.fileExport, size: KIconSize.sm),
              label: Text(l10n.skinsPreviewExport),
              onPressed: canExport ? onExportPreview : null,
            ),
        ],
      ),
    );

    if (sideBySide) return content;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.vertical(top: KRadius.xl.topLeft),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }

  Widget _controlsRow(
    BuildContext context, {
    required AppLocalizations l10n,
    required bool waveBased,
    required bool sideBySide,
  }) {
    final themeSeg = KSegmented<bool>(
      semanticLabel: l10n.skinsPreviewThemeLabel,
      value: previewDark,
      onChanged: onPreviewDarkChanged,
      segments: [
        KSegment(value: false, label: l10n.skinsPreviewThemeLight),
        KSegment(value: true, label: l10n.skinsPreviewThemeDark),
      ],
    );
    final lines = data.partPreview != null;
    if (!waveBased && !lines) return themeSeg;
    // The second switch: the translation for lyrics, the waveform for a seek
    // bar.
    final waveSeg = KSegmented<bool>(
      semanticLabel: lines
          ? l10n.skinsPreviewTextLabel
          : l10n.skinsPreviewWaveLabel,
      value: lines ? translated : hasWaveform,
      onChanged: lines ? onTranslatedChanged : onHasWaveformChanged,
      segments: lines
          ? [
              KSegment(value: false, label: l10n.skinsPreviewTextOriginal),
              KSegment(value: true, label: l10n.skinsPreviewTextTranslated),
            ]
          : [
              KSegment(value: true, label: l10n.skinsPreviewWaveYes),
              KSegment(value: false, label: l10n.skinsPreviewWaveNo),
            ],
    );
    if (sideBySide || isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x2,
        children: [themeSeg, waveSeg],
      );
    }
    return Row(
      spacing: KSpace.x2,
      children: [
        Expanded(flex: 4, child: themeSeg),
        Expanded(flex: 5, child: waveSeg),
      ],
    );
  }

  String _updateLabel(AppLocalizations l10n) =>
      l10n.skinsPreviewUpdateTo(data.updateVersion ?? (data.version ?? 1) + 1);

  /// The whole set first, then the shown part alone.
  Widget _setButtons(AppLocalizations l10n) {
    VoidCallback? take(List<String> parts) {
      if (!data.isInstalled) {
        return !waiting && canInstall && !data.broken
            ? () => onInstallAndUse(parts)
            : null;
      }
      return data.drawable
          ? () => onUseInstalled(data.installId!, data.name, parts)
          : null;
    }

    final part = data.part;
    return Wrap(
      spacing: KSpace.x2,
      runSpacing: KSpace.x2,
      alignment: WrapAlignment.center,
      children: [
        if (data.hasUpdate)
          FilledButton(
            onPressed: () => onUpdateInstalled(data.installId!, data.name),
            child: Text(_updateLabel(l10n)),
          ),
        if (data.wholeInUse)
          FilledButton(onPressed: null, child: Text(l10n.skinsPreviewSetInUse))
        else ...[
          FilledButton(
            onPressed: take(data.set),
            child: Text(
              data.isInstalled
                  ? l10n.skinsPreviewUseSet
                  : l10n.skinsPreviewInstallAndUseSet,
            ),
          ),
          if (!data.partsInUse.contains(part))
            FilledButton.tonal(
              onPressed: take([part]),
              child: Text(skinPartScreen(part).onlyLabel(l10n)),
            ),
        ],
      ],
    );
  }

  Widget _actionButtons(AppLocalizations l10n) {
    String updateLabel() => _updateLabel(l10n);
    if (busyAction) {
      return KMainButton(
        busy: true,
        onPressed: null,
        label: data.hasUpdate
            ? updateLabel()
            : data.isInstalled
            ? l10n.skinsPreviewUse
            : l10n.skinsPreviewInstallAndUse,
        busyLabel: data.hasUpdate
            ? l10n.skinsPreviewUpdating
            : l10n.skinsPreviewInstalling,
      );
    }
    if (!data.isInstalled) {
      return FilledButton(
        onPressed: !waiting && canInstall && !data.broken
            ? () => onInstallAndUse([data.part])
            : null,
        child: Text(l10n.skinsPreviewInstallAndUse),
      );
    }
    final installId = data.installId!;
    if (data.hasUpdate) {
      return Wrap(
        spacing: KSpace.x2,
        runSpacing: KSpace.x2,
        children: [
          FilledButton(
            onPressed: () => onUpdateInstalled(installId, data.name),
            child: Text(updateLabel()),
          ),
          if (data.inUse)
            FilledButton.tonal(
              onPressed: null,
              child: Text(l10n.skinsPreviewInUse),
            )
          else
            FilledButton.tonal(
              onPressed: data.drawable
                  ? () => onUseInstalled(installId, data.name, [data.part])
                  : null,
              child: Text(l10n.skinsPreviewUse),
            ),
        ],
      );
    }
    if (data.inUse) {
      return FilledButton(onPressed: null, child: Text(l10n.skinsPreviewInUse));
    }
    return FilledButton(
      onPressed: data.drawable
          ? () => onUseInstalled(installId, data.name, [data.part])
          : null,
      child: Text(l10n.skinsPreviewUse),
    );
  }
}
