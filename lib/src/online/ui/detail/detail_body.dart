import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart'
    show libraryGutter;
import '../../../library/ui/selection/selection_inset.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/actions/online_library_state.dart' show onlineSavedProvider;
import '../../state/browse/browse_queue.dart' show browseListRows;
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_queue.dart';
import '../../state/detail/detail_state.dart';
import '../../state/detail/online_detail_controller.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/online_play.dart'
    show DetailListKey, playedIdsProvider;
import '../menus/online_page_menu.dart';
import '../rows/online_section.dart';
import 'album_track_rows.dart';
import 'detail_body_play.dart';
import 'detail_hero.dart';
import 'detail_hero_actions.dart';
import 'detail_paging_footer.dart';

/// A loaded album, playlist or artist page: the hero, the `tracks` rows, the
/// plugin's sections in its order and the paging footer. Reaching the end of
/// the rows asks for the next page.
class DetailBody extends ConsumerStatefulWidget {
  const DetailBody({
    super.key,
    required this.detailKey,
    required this.loaded,
    required this.sourceName,
    this.ownerHint,
    this.random,
  });

  final DetailKey detailKey;
  final DetailLoaded loaded;
  final String sourceName;

  /// The tapped card's owner: a playlist hero's second line when the plugin
  /// names none.
  final String? ownerHint;

  /// Picks the track shuffle starts at; a test gives a seeded one.
  final math.Random? random;

  @override
  ConsumerState<DetailBody> createState() => _DetailBodyState();
}

class _DetailBodyState extends ConsumerState<DetailBody>
    with DetailBodyPlay<DetailBody> {
  @override
  DetailKey get detailKey => widget.detailKey;
  @override
  DetailLoaded get loadedDetail => widget.loaded;
  @override
  String get detailSourceName => widget.sourceName;
  @override
  math.Random? get detailRandom => widget.random;

  @override
  Widget build(BuildContext context) {
    final loaded = widget.loaded;
    final listKey = DetailListKey(detailKey);
    // Keeps the "playing" mark alive while every song row is scrolled away.
    ref.watch(playedIdsProvider(listKey));
    final canOpenArtist =
        ref.watch(onlineCapabilitiesProvider(installId))?.artist ?? false;
    final cards = detailPlayAll(detailKey, loaded);
    final webUrl = loaded.header.webUrl;
    // A live station (no duration) has no songs like it: seed from the first
    // track that has one, as the song menu does.
    final radioSeed = cards.where((c) => c.duration != null).firstOrNull;
    final canRadio =
        (ref.watch(onlineCapabilitiesProvider(installId))?.radio ?? false) &&
        radioSeed != null;
    // The link rows exist only for a link that may be copied: without them a
    // page with no track would open an empty ⋮.
    bool copyable() =>
        webUrl != null &&
        (ref.watch(copyableLinkProvider((installId, webUrl))).value ?? false);
    // A saved page can always be removed from the library from its ⋮.
    bool saved() =>
        ref
            .watch(
              onlineSavedProvider((installId, detailKey.kind, detailKey.id)),
            )
            .value ??
        false;
    return KDetailLayout(
      header: DetailHero(
        detailKey: detailKey,
        loaded: loaded,
        sourceName: widget.sourceName,
        ownerHint: widget.ownerHint,
        canOpenArtist: canOpenArtist,
        actions: DetailHeroActions(
          artist: isArtistPage,
          canPlay: cards.isNotEmpty,
          onPlay: () => playAll(shuffle: false),
          onShuffle: () => playAll(shuffle: true),
          onMenu: cards.isNotEmpty || copyable() || saved()
              ? (context, {required viaKeyboard}) => unawaited(
                  openOnlinePageMenu(
                    context,
                    detailKey: detailKey,
                    loaded: loaded,
                    sourceName: widget.sourceName,
                    ownerHint: widget.ownerHint,
                    // What the two buttons above do; an artist has no Play.
                    onPlay: isArtistPage
                        ? null
                        : () {
                            if (mounted) playAll(shuffle: false);
                          },
                    onShuffle: () {
                      if (mounted) playAll(shuffle: true);
                    },
                    onRadio: canRadio ? () => startRadio(radioSeed) : null,
                    viaKeyboard: viaKeyboard,
                  ),
                )
              : null,
        ),
      ),
      slivers: [
        // An artist's own tracks sit under a section heading; an album's or
        // playlist's numbered rows follow the hero directly.
        if (isArtistPage && loaded.rows.isNotEmpty)
          sectionTitleSliver(
            AppLocalizations.of(context).onlineTopSongsTitle,
            libraryGutter(context),
          ),
        if (loaded.rows.isNotEmpty)
          detailTrackRows(
            context,
            loaded.rows,
            listKey: listKey,
            numbered: !isArtistPage,
            showAlbum: detailKey.kind != OnlineCardKind.album,
            onPlay: playRow,
          ),
        for (var i = 0; i < loaded.sections.length; i++)
          ...onlineSectionSlivers(
            context,
            loaded.sections[i],
            listKey: listKey,
            page: playPage,
            onPlay: (card) => playInSection(loaded.sections[i], card),
            maxListRows: isArtistPage ? browseListRows : null,
            // Only an artist page cuts its lists; every page's shelves (and
            // lists with a `more` script) have a `›`.
            onSeeAll: () => openSection(i, loaded.sections[i]),
            showPlays: isArtistPage,
          ),
        DetailPagingFooter(
          loaded: loaded,
          installId: installId,
          sourceName: widget.sourceName,
          onNearEnd: () =>
              ref.read(onlineDetailProvider(detailKey).notifier).loadMore(),
          onRetry: () => unawaited(
            ref.read(onlineDetailProvider(detailKey).notifier).retry(),
          ),
        ),
        const SelectionInsetSliver(),
      ],
    );
  }
}
