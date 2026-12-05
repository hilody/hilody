import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';

/// The ♥ of a song row: filled for a favourite. The look of every row heart,
/// local or online; the caller owns where [favorite] comes from and what a
/// press does ([onPressed] null = not pressable).
class FavoriteHeartButton extends StatelessWidget {
  const FavoriteHeartButton({
    super.key,
    required this.favorite,
    required this.onPressed,
  });

  final bool favorite;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KIconButton(
      tooltip: favorite ? l10n.libraryFavoriteRemove : l10n.libraryFavoriteAdd,
      semanticLabel: l10n.libraryFavoriteLabel,
      selected: favorite,
      onPressed: onPressed,
      size: KIconSize.sm,
      // The card's right column places this slot against the duration.
      padding: const EdgeInsets.all(KSpace.x2),
      icon: KIcons.heart,
      selectedIcon: KIcons.heartFilled,
    );
  }
}
