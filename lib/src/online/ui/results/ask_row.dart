import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// Shown while the typed text has not been sent to the source: nothing leaves
/// the device until this, Enter or a pick.
class AskRow extends StatelessWidget {
  const AskRow({
    super.key,
    required this.query,
    this.sourceName,
    required this.onTap,
  });

  final String query;

  /// Null: every place is asked.
  final String? sourceName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final source = sourceName;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: KRadius.lg,
      ),
      child: KPressable(
        radius: KRadius.lg,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.x4,
              vertical: KSpace.x2,
            ),
            child: Row(
              spacing: KSpace.x4,
              children: [
                Icon(KIcons.search, color: scheme.primary),
                Expanded(
                  child: Text(
                    source == null
                        ? l10n.searchEverywhereAsk(query)
                        : l10n.searchPlaceAsk(query, source),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                const Icon(KIcons.chevronRight, size: KIconSize.sm),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
