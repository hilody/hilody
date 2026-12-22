import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// "Ảnh bìa" and the item's name. The desktop dialog also has a close action.
class CoverDialogHead extends StatelessWidget {
  const CoverDialogHead({
    super.key,
    required this.itemName,
    required this.onPick,
    this.saving = false,
  });

  final String itemName;

  /// Opens the image chooser; null while it cannot be used.
  final VoidCallback? onPick;

  /// A save is running: the close button is off too.
  final bool saving;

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
        // The outline ends at the 24 dp margin: its 48 dp target adds 4.
        sheet ? KSpace.x6 - KSpace.x1 : KSpace.x6,
        KSpace.x1,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: _titles(context, theme)),
          const KGap(KSpace.x2),
          KIconButton.yieldSpace(
            child: IconButton.outlined(
              tooltip: l10n.coverPick,
              style: IconButton.styleFrom(
                side: BorderSide(color: theme.colorScheme.outlineVariant),
                shape: const RoundedRectangleBorder(borderRadius: KRadius.sm),
                // 48 dp on desktop too: the end padding counts on it.
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              onPressed: onPick,
              icon: const Icon(KIcons.imageAdd),
            ),
          ),
          if (!sheet) kModalCloseButton(context, busy: saving),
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
