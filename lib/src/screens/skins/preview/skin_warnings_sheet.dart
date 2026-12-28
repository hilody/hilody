import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/skin_warning.dart';
import '../../../plugins/domain/skins/skin_limits.dart';

/// Width bounds of the desktop anchored warnings panel, reusing existing
/// dropdown (`KLayout.dropdownMaxWidth`) and dialog (`KLayout.dialog`) caps.
const double _desktopPanelMinWidth = KLayout.dropdownMaxWidth;
const double _desktopPanelMaxWidth = KLayout.dialog;

/// Localized single-line text for one structured [SkinWarning]. Never echoes
/// untrusted string text from the manifest file.
String formatSkinWarning(AppLocalizations l10n, SkinWarning warning) {
  final path = warning.path;
  final fallback = _fallbackText(l10n, warning);
  return switch (warning.problem) {
    SkinWarningProblem.missing => l10n.skinsWarnMissing(path, fallback),
    SkinWarningProblem.empty => l10n.skinsWarnEmpty(path, fallback),
    SkinWarningProblem.truncated => l10n.skinsWarnTruncated(
      path,
      warning.length ?? 0,
      warning.limit ?? 0,
    ),
    SkinWarningProblem.wrongType => l10n.skinsWarnWrongType(
      path,
      _expectedTypeText(l10n, warning.expectedType),
      fallback,
    ),
    SkinWarningProblem.outOfRange => l10n.skinsWarnOutOfRange(
      path,
      _formatNum(warning.min),
      _formatNum(warning.max),
      fallback,
    ),
    SkinWarningProblem.reversedRange => l10n.skinsWarnReversedRange(
      path,
      fallback,
    ),
    SkinWarningProblem.unknownValue => l10n.skinsWarnUnknownValue(
      path,
      fallback,
    ),
    SkinWarningProblem.invalidColor => l10n.skinsWarnInvalidColor(
      path,
      fallback,
    ),
    SkinWarningProblem.invalidPath => l10n.skinsWarnInvalidPath(path, fallback),
    SkinWarningProblem.droppedPart => l10n.skinsWarnDroppedPart(
      path,
      warning.part ?? '',
    ),
    SkinWarningProblem.unsupportedPart => l10n.skinsWarnUnsupportedPart(
      path,
      warning.part ?? '',
    ),
    SkinWarningProblem.lowContrast => l10n.skinsWarnLowContrast(path, fallback),
    SkinWarningProblem.wrongCombination => l10n.skinsWarnWrongCombination(path),
    SkinWarningProblem.previewNotFound => l10n.skinsWarnPreviewNotFound(
      path,
      fallback,
    ),
    SkinWarningProblem.previewTooLarge => l10n.skinsWarnPreviewTooLarge(
      path,
      // reuse-ok: byte-size: the sentence has its own KB and a limit
      ((warning.limit ?? maxSkinPreviewBytes) / 1024).round(),
      fallback,
    ),
    SkinWarningProblem.previewUnreadable => l10n.skinsWarnPreviewUnreadable(
      path,
      fallback,
    ),
    SkinWarningProblem.previewInvalidFormat =>
      l10n.skinsWarnPreviewInvalidFormat(path, fallback),
    SkinWarningProblem.previewAnimated => l10n.skinsWarnPreviewAnimated(
      path,
      fallback,
    ),
    SkinWarningProblem.previewWrongExtension =>
      l10n.skinsWarnPreviewWrongExtension(path, fallback),
    SkinWarningProblem.previewDimensionsTooLarge =>
      l10n.skinsWarnPreviewDimTooLarge(
        path,
        warning.width ?? 0,
        warning.height ?? 0,
        warning.limit ?? maxSkinPreviewSide,
        fallback,
      ),
    SkinWarningProblem.previewUnexpectedDimensions =>
      l10n.skinsWarnPreviewDimUnexpected(
        path,
        warning.width ?? 0,
        warning.height ?? 0,
        warning.expectedWidth ?? seekbarPreviewWidth,
        warning.expectedHeight ?? seekbarPreviewHeight,
        fallback,
      ),
  };
}

String _expectedTypeText(AppLocalizations l10n, SkinExpectedType? type) =>
    switch (type) {
      SkinExpectedType.string || null => l10n.skinsWarnTypeString,
      SkinExpectedType.number => l10n.skinsWarnTypeNumber,
      SkinExpectedType.integer => l10n.skinsWarnTypeInteger,
      SkinExpectedType.boolean => l10n.skinsWarnTypeBoolean,
      SkinExpectedType.object => l10n.skinsWarnTypeObject,
      SkinExpectedType.numberPair => l10n.skinsWarnTypeNumberPair,
      SkinExpectedType.previewSpec => l10n.skinsWarnTypePreviewSpec,
      SkinExpectedType.pausedFrame => l10n.skinsWarnTypePausedFrame,
    };

String _fallbackText(AppLocalizations l10n, SkinWarning warning) =>
    switch (warning.fallback) {
      SkinWarningFallback.value => l10n.skinsWarnFallbackValue(
        _formatReplacement(warning.replacement),
      ),
      SkinWarningFallback.emptyText => l10n.skinsWarnFallbackEmpty,
      SkinWarningFallback.truncated => l10n.skinsWarnFallbackDefault,
      SkinWarningFallback.emptyPreview => l10n.skinsWarnFallbackEmptyPreview,
      SkinWarningFallback.centerCropped => l10n.skinsWarnFallbackCenterCrop,
      SkinWarningFallback.defaultValue => l10n.skinsWarnFallbackDefault,
      SkinWarningFallback.dropped => l10n.skinsWarnFallbackDropped,
    };

String _formatNum(num? value) {
  if (value == null) return '?';
  if (value is int) return '$value';
  return value == value.truncateToDouble() ? '${value.toInt()}' : '$value';
}

String _formatReplacement(Object? value) => switch (value) {
  num n => _formatNum(n),
  bool b => '$b',
  String s => s,
  List<Object?> list => '[${list.map(_formatReplacement).join(', ')}]',
  _ => '',
};

/// Single-line warning trigger under the description in Xem thử:
/// `⚠ N giá trị sai trong skin.json · Xem`.
///
/// Opens a bottom sheet on mobile or an anchored panel right under
/// the line on desktop. Esc, Back, or tapping outside closes it and returns
/// focus to this row.
class SkinWarningsRow extends StatefulWidget {
  const SkinWarningsRow({super.key, required this.warnings});

  final SkinWarnings warnings;

  @override
  State<SkinWarningsRow> createState() => _SkinWarningsRowState();
}

class _SkinWarningsRowState extends State<SkinWarningsRow> {
  final _rowKey = GlobalKey();
  final _focusNode = FocusNode();
  bool _focused = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final rect = kAnchorRectOf(_rowKey);
    if (desktop && rect != null) {
      await showKAnchoredPanel<void>(
        context,
        anchor: rect,
        stayBelow: true,
        insetRows: false,
        returnFocus: _focusNode,
        builder: (_) => SizedBox(
          width: rect.width.clamp(_desktopPanelMinWidth, _desktopPanelMaxWidth),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxHeight: KLayout.dropdownMaxHeight,
            ),
            child: _SkinWarningsContent(
              warnings: widget.warnings,
              inSheet: false,
              anchored: true,
            ),
          ),
        ),
      );
      return;
    }
    await showKSheet<void>(
      context,
      maxWidth: _desktopPanelMaxWidth,
      desktopMaxHeight: KLayout.dropdownMaxHeight,
      returnFocus: _focusNode,
      builder: (context) => _SkinWarningsContent(
        warnings: widget.warnings,
        inSheet: kHostIsSheet(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final label = l10n.skinsWarningsLine(widget.warnings.total);
    return KeyedSubtree(
      key: _rowKey,
      child: Semantics(
        button: true,
        label: '$label · ${l10n.skinsWarningsView}',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            focusNode: _focusNode,
            borderRadius: KRadius.sm,
            onFocusChange: (v) => setState(() => _focused = v),
            onTap: () => unawaited(_open()),
            child: KFocusRing(
              focused: _focused,
              radius: KRadius.sm,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: desktop
                      ? KLayout.dropdownRowVisible
                      : KLayout.minTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: KSpace.x1),
                  child: Row(
                    children: [
                      Icon(
                        KIcons.warning,
                        size: KIconSize.sm,
                        color: scheme.tertiary,
                      ),
                      const KGap(KSpace.x2),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: label,
                                style: text.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              TextSpan(
                                text: ' · ',
                                style: text.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              TextSpan(
                                text: l10n.skinsWarningsView,
                                style: text.bodyMedium?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SkinWarningsContent extends StatelessWidget {
  const _SkinWarningsContent({
    required this.warnings,
    required this.inSheet,
    this.anchored = false,
  });

  final SkinWarnings warnings;
  final bool inSheet;
  final bool anchored;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final visible = warnings.items.take(maxSkinWarnings).toList();
    final overflow = warnings.total - visible.length;
    final padding = inSheet
        ? const EdgeInsets.fromLTRB(KSpace.x6, KSpace.x2, KSpace.x6, KSpace.x7)
        : const EdgeInsets.all(KSpace.x4);
    return SingleChildScrollView(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          kModalTitleRow(
            context,
            Text(
              l10n.skinsWarningsLine(warnings.total),
              style: pickerTitleStyle(text, compact: anchored),
            ),
            compact: anchored,
          ),
          const KGap(KSpace.x1),
          Text(
            l10n.skinsWarningsIntro,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const KGap(KSpace.x3),
          for (final item in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: KSpace.x2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('• ', style: text.bodyMedium),
                  Expanded(
                    child: Text(
                      formatSkinWarning(l10n, item),
                      style: text.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          if (overflow > 0)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('• ', style: text.bodyMedium),
                Expanded(
                  child: Text(
                    l10n.skinsWarningsMore(overflow),
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
