import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// What takes the place of a list that cannot be read: the sentence and the
/// button that reads it again, above the floating dock.
class LibraryLoadFailed extends StatelessWidget {
  const LibraryLoadFailed({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KSpace.x6,
          KSpace.x6,
          KSpace.x6,
          KSpace.x6 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: KSpace.x3,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                l10n.libraryLoadFailed,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            KErrorAction(label: l10n.libraryRetry, onPressed: onRetry),
          ],
        ),
      ),
    );
  }
}
