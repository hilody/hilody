import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// Skeleton of a song row whose page is still being read: a loading
/// `KMediaCard` (grey cover box and placeholder bars), the same size as a real
/// row and hidden from semantics. Shared by the song lists and the selection
/// panel. [filled] false (the selection panel, which has a surface of its
/// own) leaves out the neutral row fill. [numbered] rows (an album's) keep
/// the number column of loaded rows, [numberMax] giving its width.
class SongRowPlaceholder extends StatelessWidget {
  const SongRowPlaceholder({
    super.key,
    this.filled = true,
    this.numbered = false,
    this.numberMax,
  });

  final bool filled;
  final bool numbered;
  final int? numberMax;

  @override
  Widget build(BuildContext context) => KMediaCard(
    title: '',
    loading: true,
    filled: filled,
    position: numbered ? 0 : null,
    positionMax: numberMax,
  );
}

/// A song row whose page could not be read: "Could not load" and a Retry, in
/// the place of the row, so the message is where the user is looking.
class SongRowFailed extends StatelessWidget {
  const SongRowFailed({
    super.key,
    required this.extent,
    required this.onRetry,
    this.filled = true,
  });

  final double extent;

  /// As [SongRowPlaceholder.filled].
  final bool filled;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    // Same look as KMediaCard: the row fill, flat on mobile, a radius-14
    // card on desktop.
    final flat = FormFactor.of(context) == FormFactor.mobile;
    return Padding(
      padding: const EdgeInsets.only(bottom: KMediaCard.gap),
      child: SizedBox(
        height: extent - KMediaCard.gap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: filled
                ? KRowColors.fill(Theme.of(context).brightness)
                : null,
            borderRadius: flat ? null : BorderRadius.circular(14),
          ),
          child: Padding(
            // The row padding of a loaded row on both sides, so the Retry
            // button ends where the ⋮ of a loaded row ends.
            padding: const EdgeInsets.symmetric(
              horizontal: KMediaCard.sidePadding,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.libraryLoadFailed,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.error),
                  ),
                ),
                KErrorAction(label: l10n.libraryRetry, onPressed: onRetry),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
