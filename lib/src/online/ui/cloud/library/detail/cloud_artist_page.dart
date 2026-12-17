import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../l10n/gen/app_localizations.dart';
import '../../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../../library/ui/collections/album_tile.dart'
    show albumCardMaxWidth, albumCardSpacing;
import '../../../../../library/ui/selection/selection_inset.dart';
import '../../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../rows/online_section.dart' show sectionTitleSliver;
import '../../../source/refresh_keys.dart';
import '../../cloud_kinds.dart';
import '../library_card_grid.dart';
import 'cloud_detail_hero.dart';

/// Detail page for a cloud library artist showing the artist hero and albums.
class CloudArtistPage extends ConsumerWidget {
  const CloudArtistPage({
    super.key,
    required this.kind,
    required this.accountUid,
    required this.artistId,
    this.cardHint,
  });

  final CloudKind kind;
  final String accountUid;
  final String artistId;
  final CloudArtistCard? cardHint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final account = resolveCloudAccount(ref, accountUid);
    final accountName = account?.name ?? kind.shortTitle;
    final provider = cloudArtistDetailProvider((kind: kind.name, id: artistId));
    final asyncDetail = ref.watch(provider);
    Future<void> refresh() => ref.read(provider.notifier).refresh();

    return RefreshKeys(
      onRefresh: () => unawaited(refresh()),
      child: CloudDetailShell<CloudArtistDetail>(
        kind: kind,
        accountUid: accountUid,
        accountName: accountName,
        nameHint: cardHint?.name,
        kindLabel: l10n.onlineKindArtist,
        circle: true,
        numbered: false,
        asyncResult: asyncDetail,
        isEmpty: (d) => d.albums.isEmpty,
        titleOf: (d) => d.artist.name,
        onRefresh: refresh,
        builder: (context, detail) {
          final artist = detail.artist;
          final albums = detail.albums;
          final gutter = libraryGutter(context);
          final scaler = MediaQuery.textScalerOf(context);
          final effectiveAccount =
              account ??
              (
                uid: accountUid,
                kind: kind.name,
                name: accountName,
                account: '',
                root: '',
                addedAt: 0,
                lastScanAt: null,
              );
          return KDetailLayout(
            header: CloudDetailHero(
              kind: kind,
              accountUid: accountUid,
              coverRef: artist.coverRef,
              placeholderSeed: artist.id,
              title: artist.name,
              line2: l10n.libraryAlbumCount(artist.albumCount ?? albums.length),
              line3: '${l10n.onlineKindArtist} · $accountName',
              circle: true,
              placeholderIcon: KIcons.artists,
            ),
            slivers: [
              sectionTitleSliver(l10n.onlineKindAlbum, gutter),
              SliverPadding(
                padding: const EdgeInsets.only(top: KSpace.x2),
                sliver: KCollectionGrid(
                  itemCount: albums.length,
                  maxTileWidth: albumCardMaxWidth,
                  spacing: albumCardSpacing,
                  footerExtent: KGridCard.footerExtent(scaler, filled: true),
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  itemBuilder: (_, i) => CloudAlbumTile(
                    kind: kind,
                    account: effectiveAccount,
                    album: albums[i],
                  ),
                ),
              ),
              const SelectionInsetSliver(),
            ],
          );
        },
      ),
    );
  }
}
