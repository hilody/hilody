import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// "Ảnh bìa" and the item's name. The desktop dialog also has a close action.
class CoverDialogHead extends StatelessWidget {
  const CoverDialogHead({
    super.key,
    required this.itemName,
    required this.onPick,
  });

  final String itemName;

  /// Opens the image chooser; null while the dialog is saving.
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final sheet = kHostIsSheet(context);
    return Padding(
      // Desktop: 24 above the title. Mobile: the sheet's grip already sits
      // above. 4 below on both.
      padding: EdgeInsets.fromLTRB(
        KSpace.x6,
        sheet ? 0 : KSpace.x6,
        KSpace.x6,
        KSpace.x1,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Titles at the left, the button at the right edge; when the row is
          // narrow they share it and only the button label ellipsizes.
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: _titles(context, theme)),
                const KGap(KSpace.x3),
                Flexible(
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KSpace.x6,
                      ),
                    ),
                    onPressed: onPick,
                    icon: const Icon(KIcons.imageAdd, size: KIconSize.sm),
                    label: Text(
                      l10n.coverPick,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!sheet) kModalCloseButton(context, busy: onPick == null),
        ],
      ),
    );
  }

  Widget _titles(BuildContext context, ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            AppLocalizations.of(context).coverDialogTitle,
            style: pickerTitleStyle(theme.textTheme),
          ),
        ),
        if (itemName.isNotEmpty)
          Text(
            itemName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
