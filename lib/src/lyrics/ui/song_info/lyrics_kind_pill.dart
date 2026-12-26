import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/lyrics.dart';
import '../online/online_labels.dart';

/// The "Karaoke" / "Đồng bộ" / "Thường" pill: karaoke is `primaryContainer`,
/// synced `tertiaryContainer`, plain a quiet neutral.
class LyricsKindPill extends StatelessWidget {
  const LyricsKindPill({super.key, required this.kind});

  final LyricsKind kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color fill, Color on) = switch (kind) {
      LyricsKind.karaoke => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      LyricsKind.synced => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      LyricsKind.plain => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(color: fill, borderRadius: KRadius.xs),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.x2,
          vertical: KSpace.x1,
        ),
        child: Text(
          onlineKindLabel(AppLocalizations.of(context), kind),
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: on, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
