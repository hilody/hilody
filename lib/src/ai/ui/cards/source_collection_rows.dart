import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../chat_row_extent.dart';
import '../markdown/chat_markdown_model.dart' show chatListMaxRows;
import '../tool_result_rows.dart';

/// Compact, non-tappable collection rows (`album`, `artist`, `playlist`) inside
/// an open source tool card. Follows the same 8-row capped-scroll rule as song
/// lists; artist covers are round.
class SourceCollectionRows extends StatelessWidget {
  const SourceCollectionRows({super.key, required this.collections});

  final List<SourceCollectionItem> collections;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x2 + 2),
      child: Semantics(
        container: true,
        label: collectionListSemanticsLabel(l10n, collections),
        child: KCappedList(
          itemCount: collections.length,
          maxVisible: chatListMaxRows,
          gap: chatListGap,
          rowExtent: chatSongRowExtent(
            context,
            cover: KIconSize.xl,
            vertical: KSpace.x1,
          ),
          itemBuilder: (context, i) => _CollectionRow(item: collections[i]),
        ),
      ),
    );
  }
}

class _CollectionRow extends StatelessWidget {
  const _CollectionRow({required this.item});

  final SourceCollectionItem item;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isArtist = item.kind == 'artist';
    final kindLabel = switch (item.kind) {
      'album' => l10n.aiChatSourceKindAlbum,
      'artist' => l10n.aiChatSourceKindArtist,
      'playlist' => l10n.aiChatSourceKindPlaylist,
      _ => item.kind,
    };
    final subtitle = [
      if (kindLabel.isNotEmpty) kindLabel,
      if (item.artist.isNotEmpty) item.artist,
    ].join(' · ');
    final placeholderIcon = switch (item.kind) {
      'album' => KIcons.album,
      'artist' => KIcons.artists,
      'playlist' => KIcons.playlists,
      _ => KIcons.online,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.x1 + 2,
        vertical: KSpace.x1,
      ),
      child: Row(
        children: [
          KCover(
            image: null,
            size: KIconSize.xl,
            radius: isArtist ? null : KRadius.xs,
            circle: isArtist,
            placeholderSeed: '${item.kind}:${item.title}:${item.artist}',
            placeholderIcon: placeholderIcon,
          ),
          const SizedBox(width: KSpace.x3 - 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Picks the localized screen-reader label for a source card's collection list.
String collectionListSemanticsLabel(
  AppLocalizations l10n,
  List<SourceCollectionItem> collections,
) {
  final kinds = {for (final c in collections) c.kind};
  if (kinds.length == 1) {
    return switch (kinds.single) {
      'album' => l10n.aiChatSourceSummaryAlbums(collections.length),
      'artist' => l10n.aiChatSourceSummaryArtists(collections.length),
      'playlist' => l10n.aiChatSourceSummaryPlaylists(collections.length),
      _ => l10n.aiChatSourceCollectionList(collections.length),
    };
  }
  return l10n.aiChatSourceCollectionList(collections.length);
}

/// Picks the localized section heading for a source card's collection list.
String collectionSectionHeading(
  AppLocalizations l10n,
  List<SourceCollectionItem> collections, {
  String? page,
}) {
  final kinds = {for (final c in collections) c.kind};
  if (kinds.length == 1) {
    return switch (kinds.single) {
      'album' =>
        page == 'artist'
            ? l10n.aiChatSourceHeadingArtistAlbums
            : l10n.aiChatSourceHeadingAlbums,
      'playlist' => l10n.aiChatSourceHeadingPlaylists,
      'artist' => l10n.aiChatSourceHeadingArtists,
      _ => l10n.aiChatSourceHeadingCollections,
    };
  }
  return l10n.aiChatSourceHeadingCollections;
}
