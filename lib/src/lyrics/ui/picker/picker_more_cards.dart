import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// Nothing to list: the sources found nothing, or none is installed.
class PickerEmpty extends StatelessWidget {
  const PickerEmpty({super.key, required this.sourceCount});

  final int sourceCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // On the mockup's tinted card (`surfaceContainerHighest`, radius 20); the
    // card fills the pane because `KEmpty` needs a bounded height to scroll
    // at large text.
    return Padding(
      padding: const EdgeInsets.all(KSpace.x2),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          shape: KShape.of(KRadius.lg),
        ),
        child: KEmpty(
          icon: KIcons.search,
          message: sourceCount == 0
              ? l10n.lyricsSettingsSourcesEmpty
              : l10n.lyricsPickerEmptyNotFound(sourceCount),
        ),
      ),
    );
  }
}
