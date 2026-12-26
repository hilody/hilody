import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../state/browse/offline_tracks_providers.dart';

/// "No network" strip above a song list: how many of the listed songs [ids] are
/// dimmed for that, and how many still play. Nothing while none is dimmed.
class OfflineNote extends ConsumerWidget {
  const OfflineNote({super.key, required this.ids, required this.gutter});

  /// May repeat a song; each counts once.
  final Iterable<TrackId> ids;
  final double gutter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(offlineTracksProvider);
    if (offline == null) return const SizedBox.shrink();
    final listed = ids.toSet();
    final count = listed.where(offline.waiting.contains).length;
    if (count == 0) return const SizedBox.shrink();
    final kept = listed.where(offline.kept.contains).length;
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
      child: KInlineNotice(
        icon: KIcons.offlineNetwork,
        title: l10n.libraryOfflineNoteTitle,
        message: kept == 0
            ? l10n.libraryOfflineNote(count)
            : l10n.libraryOfflineNoteKept(kept, count),
      ),
    );
  }
}
