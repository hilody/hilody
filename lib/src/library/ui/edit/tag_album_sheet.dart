import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/remote_covers.dart';
import '../../../media/domain/track_info.dart';
import '../../domain/tags/track_edit_op.dart';
import '../browse/item_covers.dart';
import '../browse/library_labels.dart';

/// The answer of one question: the chosen album's id, null for an album of the
/// songs' own.
typedef AlbumAnswer = ({String? albumId});

/// Asks which of the albums of one name the songs join. A tap answers; null
/// when closed without one. [covers] holds the songs the covers come from.
Future<AlbumAnswer?> askTagAlbum(
  BuildContext context,
  AlbumQuestion question, {
  required String album,
  required Map<int, TrackInfo> covers,
}) {
  final l10n = AppLocalizations.of(context);
  final count = question.candidates.length;
  final songs = question.trackIds.length;
  return showKSheet<AlbumAnswer>(
    context,
    maxWidth: 460,
    builder: (context) {
      final theme = Theme.of(context);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x6,
              KSpace.x4,
              KSpace.x4,
              KSpace.x2,
            ),
            child: kModalTitleRow(
              context,
              Semantics(
                header: true,
                child: Text(
                  l10n.tagEditAlbumPickTitle,
                  style: pickerTitleStyle(theme.textTheme),
                ),
              ),
            ),
          ),
          // The sentence holds the album name: it scrolls with the rows, so a
          // long one never pushes them out.
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: KSpace.x2),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    KSpace.x6,
                    0,
                    KSpace.x6,
                    KSpace.x2,
                  ),
                  child: Text(
                    songs > 1
                        ? l10n.tagEditAlbumPickBodyMany(count, album, songs)
                        : l10n.tagEditAlbumPickBody(count, album),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                for (final c in question.candidates)
                  _AlbumRow(candidate: c, info: covers[c.coverTrackId.value]),
                SelectionRow.action(
                  // A subtitle would sit beside the title on desktop.
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.tagEditAlbumOwn),
                      Text(
                        songs > 1
                            ? l10n.tagEditAlbumOwnSubMany(songs)
                            : l10n.tagEditAlbumOwnSub,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  onTap: () =>
                      Navigator.of(context).pop<AlbumAnswer>((albumId: null)),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// The Library's album row.
class _AlbumRow extends StatelessWidget {
  const _AlbumRow({required this.candidate, required this.info});

  final AlbumCandidate candidate;
  final TrackInfo? info;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = candidate;
    final artist = c.artist ?? l10n.libraryVariousArtists;
    final edges = KRowEdgesScope.maybeOf(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: edges.sideGap),
      child: KMediaCard(
        title: c.title,
        line2: [artist, if (c.year != null) '${c.year}'].join(' • '),
        line3: l10n.libraryAlbumStats(
          c.trackCount,
          minutesOf(c.duration.inMilliseconds),
        ),
        leading: AlbumCover(
          itemKey: c.key.encode(),
          coverKey: c.coverKey,
          remoteCover: info?.remote == null
              ? null
              : remoteCoverOfTrack(info!.remote!),
          dimension: KMediaCard.coverSize,
          radius: KMediaCard.coverRadius,
        ),
        onTap: () =>
            Navigator.of(context).pop<AlbumAnswer>((albumId: c.albumId)),
        filled: false,
        startInset: edges.mediaStartInset,
        style: edges.mediaStyle,
      ),
    );
  }
}
