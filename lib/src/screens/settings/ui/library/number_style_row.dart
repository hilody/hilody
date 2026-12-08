import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../state/display_settings.dart';
import 'number_style_preview.dart';

/// "Number style" row: where the number of a numbered list row is drawn. The
/// choice applies at once, app-wide, through the scope at the app root.
class NumberStyleRow extends ConsumerStatefulWidget {
  const NumberStyleRow({super.key});

  @override
  ConsumerState<NumberStyleRow> createState() => _NumberStyleRowState();
}

class _NumberStyleRowState extends ConsumerState<NumberStyleRow> {
  final _anchor = GlobalKey();

  static String _name(AppLocalizations l10n, KRowNumberStyle s) => switch (s) {
    KRowNumberStyle.onCover => l10n.settingsLibraryNumberStyleOnCover,
    KRowNumberStyle.column => l10n.settingsLibraryNumberStyleColumn,
  };

  Future<void> _pick(AppLocalizations l10n, KRowNumberStyle current) async {
    // Taken before the await: the picker may outlive this row.
    final notifier = ref.read(numberStyleProvider.notifier);
    final chosen = await showPreviewCardPicker<KRowNumberStyle>(
      context: context,
      anchor: _anchor,
      anchorAlign: KAnchorAlign.end,
      title: l10n.settingsLibraryNumberStyle,
      caption: l10n.settingsLibraryNumberStyleCaption,
      selected: current,
      options: [
        for (final s in KRowNumberStyle.values)
          KPreviewOption<KRowNumberStyle>(
            value: s,
            title: _name(l10n, s),
            customisable: false,
            preview: NumberStylePreview(style: s),
          ),
      ],
    );
    if (chosen == null || chosen == current) return;
    await notifier.set(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = ref.watch(numberStyleProvider);
    return SetupValueRow(
      anchorKey: _anchor,
      icon: KIcons.trackNumber,
      title: Text(l10n.settingsLibraryNumberStyle),
      value: Text(_name(l10n, style)),
      onTap: () => _pick(l10n, style),
    );
  }
}
