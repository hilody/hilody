import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/cloud/cloud_account_states_impl.dart'
    show CloudAccountView;
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/collections/album_tile.dart';
import '../../../library/ui/collections/artist_tile.dart';
import '../../../library/ui/songs/song_row_placeholder.dart';
import '../../../library/ui/songs/song_tile.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../../online/domain/results/result_kind.dart';
import '../../../online/domain/results/search_hit.dart';
import '../../../online/state/results/everywhere_view.dart';
import '../../../online/state/search/online_play.dart' show SearchListKey;
import '../../../online/ui/cloud/cloud_kinds.dart';
import '../../../online/ui/cloud/folder/folder_cloud_row.dart'
    show cloudSongForBrowsedFile;
import '../../../online/ui/cloud/library/cloud_song_row.dart';
import '../../../online/ui/cloud/library/library_card_grid.dart';
import '../../../online/ui/results/results_chips.dart' show resultKindTitle;
import '../../../online/ui/rows/online_card_lines.dart'
    show onlineCardFooterExtent;
import '../../../online/ui/rows/online_card_row.dart';
import '../../../online/ui/rows/online_card_tile.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/track_info_providers.dart';

/// A cloud account that is searched, with its source.
typedef SearchCloudAccount = ({CloudKind kind, CloudAccountView account});

/// What the rows of the search of every place need besides their own hit.
class EverywhereRows {
  const EverywhereRows({
    required this.view,
    required this.query,
    required this.names,
    required this.clouds,
    required this.playContext,
    required this.onPlay,
    required this.marked,
  });

  final EverywhereView view;
  final String query;

  /// Source name of each install.
  final Map<String, String> names;

  /// Several places are listed: a cloud result says its account.
  final bool marked;

  /// The cloud accounts searched, by uid.
  final Map<String, SearchCloudAccount> clouds;
  final PlayContext playContext;

  /// A tap on the song [SearchHit].
  final void Function(SearchHit tapped) onPlay;

  /// The song rows of [hits]; a null one is grey.
  Widget songs(BuildContext context, List<SearchHit?> hits) {
    final libraryIds = <TrackId>[
      for (final hit in hits)
        if (hit is LibrarySongHit) hit.id,
    ];
    final at = {for (final (i, id) in libraryIds.indexed) id: i};
    final extent = KMediaCard.extentOf(MediaQuery.textScalerOf(context));
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: libraryRowGutter(context)),
      sliver: SliverFixedExtentList(
        itemExtent: extent,
        delegate: SliverChildBuilderDelegate(childCount: hits.length, (_, i) {
          final hit = hits[i];
          return switch (hit) {
            LibrarySongHit(:final id) => Consumer(
              key: ValueKey(hit.key),
              builder: (context, ref, _) {
                final row = ref.watch(trackInfoProvider(id));
                final info = row.value;
                if (info != null) {
                  return SongTile(
                    info: info,
                    index: at[id]!,
                    ids: libraryIds,
                    playContext: playContext,
                    onPlay: () => onPlay(hit),
                  );
                }
                return row.hasError
                    ? SongRowFailed(
                        extent: extent,
                        onRetry: () => ref.invalidate(trackInfoProvider(id)),
                      )
                    : const SongRowPlaceholder();
              },
            ),
            SourceCardHit(:final installId, :final card) => Consumer(
              key: ValueKey(hit.key),
              builder: (context, ref, _) {
                final id = view.trackOf(hit);
                return OnlineCardRow(
                  card: card,
                  listKey: SearchListKey((installId: installId, query: query)),
                  mark: names[installId],
                  playing: id != null && ref.watch(isCurrentTrackProvider(id)),
                  onPlay: () => onPlay(hit),
                );
              },
            ),
            CloudSongHit(:final accountUid, :final song, :final file)
                when clouds.containsKey(accountUid) =>
              CloudSongRow(
                key: ValueKey(hit.key),
                kind: clouds[accountUid]!.kind,
                accountUid: accountUid,
                accountName: clouds[accountUid]!.account.name,
                listKey: 'cloud:search-all:$accountUid:$query',
                song: file == null ? song : cloudSongForBrowsedFile(file),
                localCoverKey: file?.coverKey,
                showAlbum: file == null,
                anyAccount: true,
                marked: marked,
                played: view.trackOf(hit),
                onPlay: () => onPlay(hit),
              ),
            _ => const SongRowPlaceholder(),
          };
        }),
      ),
    );
  }

  /// One card of an album, artist or playlist; null = grey.
  Widget _card(
    AppLocalizations l10n,
    ResultKind kind,
    SearchHit? hit,
    double footer,
  ) => switch (hit) {
    LibraryAlbumHit(:final album) => AlbumCard(
      key: ValueKey(hit.key),
      album: album,
    ),
    LibraryArtistHit(:final artist) => ArtistCard(
      key: ValueKey(hit.key),
      artist: artist,
      placeName: l10n.navLibrary,
    ),
    SourceCardHit(:final installId, :final card) => OnlineCardTile(
      key: ValueKey(hit.key),
      card: card,
      listKey: SearchListKey((installId: installId, query: query)),
      cellFooterExtent: footer,
      mark: names[installId],
      placeName: names[installId],
    ),
    CloudAlbumHit(:final accountUid, :final album)
        when clouds.containsKey(accountUid) =>
      CloudAlbumTile(
        key: ValueKey(hit.key),
        kind: clouds[accountUid]!.kind,
        account: clouds[accountUid]!.account,
        album: album,
        anyAccount: true,
        marked: marked,
      ),
    CloudArtistHit(:final accountUid, :final artist)
        when clouds.containsKey(accountUid) =>
      CloudArtistTile(
        key: ValueKey(hit.key),
        kind: clouds[accountUid]!.kind,
        account: clouds[accountUid]!.account,
        artist: artist,
        anyAccount: true,
        marked: marked,
      ),
    _ => KShelfSkeletonTile(
      kind: switch (kind) {
        ResultKind.artists => KShelfSkeletonKind.artist,
        ResultKind.playlists => KShelfSkeletonKind.playlist,
        _ => KShelfSkeletonKind.album,
      },
    ),
  };

  /// Height under the cover of the tallest card of [hits].
  double _footer(BuildContext context, ResultKind kind, List<SearchHit?> hits) {
    final scaler = MediaQuery.textScalerOf(context);
    return math.max(
      // Only album cards have a fill; the height must not change when the
      // grey cards leave.
      KGridCard.footerExtent(scaler, filled: kind == ResultKind.albums),
      // One card stands for all: a list of cards holds one kind.
      onlineCardFooterExtent(scaler, [
        for (final hit in hits.whereType<SourceCardHit>().take(1)) hit.card,
      ]),
    );
  }

  /// The shelf of [kind] on "Tất cả".
  Widget shelf(
    BuildContext context,
    ResultKind kind,
    List<SearchHit?> hits, {
    required VoidCallback onSeeAll,
  }) {
    final l10n = AppLocalizations.of(context);
    final title = resultKindTitle(l10n, kind);
    final width = KLayout.shelfCard(
      FormFactor.of(context),
      MediaQuery.textScalerOf(context),
    );
    final footer = _footer(context, kind, hits);
    return SliverPadding(
      padding: const EdgeInsets.only(bottom: KSpace.x3),
      sliver: SliverToBoxAdapter(
        child: KShelf(
          title: title,
          itemCount: hits.length,
          itemWidth: width,
          height: width + footer,
          padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
          onSeeAll: onSeeAll,
          seeAllTooltip: l10n.libraryShelfSeeAll,
          seeAllLabel: l10n.onlineSeeAllOf(title),
          itemBuilder: (_, i) => _card(l10n, kind, hits[i], footer),
        ),
      ),
    );
  }

  /// The grid of the chip of [kind], built as it scrolls.
  Widget grid(BuildContext context, ResultKind kind, List<SearchHit?> hits) {
    final l10n = AppLocalizations.of(context);
    final footer = _footer(context, kind, hits);
    return SliverPadding(
      padding: const EdgeInsets.only(top: KSpace.x2, bottom: KSpace.x2),
      sliver: KCollectionGrid(
        itemCount: hits.length,
        maxTileWidth: albumCardMaxWidth,
        spacing: albumCardSpacing,
        footerExtent: footer,
        padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
        itemBuilder: (_, i) => _card(l10n, kind, hits[i], footer),
      ),
    );
  }
}
