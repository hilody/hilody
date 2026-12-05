import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart'
    show libraryGutter;
import '../../../library/ui/selection/selection_inset.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_queue.dart';
import '../../state/detail/detail_state.dart';
import '../../state/detail/online_detail_controller.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/online_play.dart' show DetailListKey;
import '../../state/search/play_queue_cards.dart';
import '../menus/online_add_to_menu.dart';
import '../menus/online_menu_actions.dart';
import '../rows/online_section.dart';
import '../search/play_feedback.dart';
import 'album_track_rows.dart';
import 'detail_hero.dart';
import 'detail_hero_actions.dart';
import 'detail_paging_footer.dart';

/// Rows of a `list` section an artist page shows: the mockup draws five.
const int detailSectionRows = 5;

/// A loaded album or artist page: the hero, the `tracks` rows, the plugin's
/// sections in its order and the paging footer. Reaching the end of the
/// rows asks for the next page.
class DetailBody extends ConsumerStatefulWidget {
  const DetailBody({
    super.key,
    required this.detailKey,
    required this.loaded,
    required this.sourceName,
    this.random,
  });

  final DetailKey detailKey;
  final DetailLoaded loaded;
  final String sourceName;

  /// Picks the track shuffle starts at; a test gives a seeded one.
  final math.Random? random;

  @override
  ConsumerState<DetailBody> createState() => _DetailBodyState();
}

class _DetailBodyState extends ConsumerState<DetailBody> {
  DetailKey get _key => widget.detailKey;
  String get _installId => _key.browse.installId;
  bool get _artist => _key.kind == OnlineCardKind.artist;

  /// Plays [index] of [queue] on this page's list.
  void _playAt(List<OnlineCard> queue, int index, {bool shuffle = false}) {
    if (index < 0 || index >= queue.length) return;
    playOnlineCard(
      context,
      ref,
      installId: _installId,
      listKey: DetailListKey(_key),
      sourceName: widget.sourceName,
      queue: queue,
      index: index,
      shuffle: shuffle,
      mounted: () => mounted,
    );
  }

  void _playRow(OnlineCard card) {
    final queue = detailRowQueue(widget.loaded);
    _playAt(queue, indexOfCard(queue, card));
  }

  /// A tap inside a section plays the section's shown tracks.
  void _playInSection(PageSection section, OnlineCard card) {
    final shown = section.layout == SectionLayout.list && _artist
        ? section.cards.take(detailSectionRows)
        : section.cards;
    final queue = [
      for (final c in shown)
        if (c.kind == OnlineCardKind.track) c,
    ];
    _playAt(queue, indexOfCard(queue, card));
  }

  /// Ends the radio run with the page.
  final _radioCancel = RunCancel();

  @override
  void dispose() {
    _radioCancel.cancel();
    super.dispose();
  }

  OnlineMenuActions get _acts => OnlineMenuActions(
    ProviderScope.containerOf(context, listen: false),
    _installId,
  );

  void _startRadio(OnlineCard seed) => unawaited(
    _acts.radio(context, seed, widget.sourceName, cancel: _radioCancel),
  );

  void _playAll({required bool shuffle}) {
    final queue = detailPlayAll(_key, widget.loaded);
    if (queue.isEmpty) return;
    _playAt(
      queue,
      shuffle ? (widget.random ?? math.Random()).nextInt(queue.length) : 0,
      shuffle: shuffle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loaded = widget.loaded;
    final listKey = DetailListKey(_key);
    final canOpenArtist =
        ref.watch(onlineCapabilitiesProvider(_installId))?.artist ?? false;
    final cards = detailPlayAll(_key, loaded);
    final webUrl = loaded.header.webUrl;
    final canCopy =
        webUrl != null &&
        (ref.watch(copyableLinkProvider((_installId, webUrl))).value ?? false);
    // A live station (no duration) has no songs like it: seed from the first
    // track that has one, as the song menu does.
    final radioSeed = cards.where((c) => c.duration != null).firstOrNull;
    final canRadio =
        (ref.watch(onlineCapabilitiesProvider(_installId))?.related ?? false) &&
        radioSeed != null;
    return KDetailLayout(
      header: DetailHero(
        detailKey: _key,
        loaded: loaded,
        sourceName: widget.sourceName,
        canOpenArtist: canOpenArtist,
        actions: DetailHeroActions(
          artist: _artist,
          canPlay: cards.isNotEmpty,
          onPlay: () => _playAll(shuffle: false),
          onShuffle: () => _playAll(shuffle: true),
          trailing: detailHeroTrailing(
            context,
            onRadio: canRadio ? () => _startRadio(radioSeed) : null,
            onAddTo: cards.isEmpty
                ? null
                : () => unawaited(
                    openOnlineAddToMenu(
                      context,
                      detailKey: _key,
                      loaded: loaded,
                      sourceName: widget.sourceName,
                    ),
                  ),
            onCopyLink: canCopy
                ? () =>
                      unawaited(_acts.copyLink(context, webUrl, fromPage: true))
                : null,
          ),
        ),
      ),
      slivers: [
        // An artist's own tracks sit under a section heading; an album's
        // numbered rows follow the hero directly.
        if (_artist && loaded.rows.isNotEmpty)
          sectionTitleSliver(
            AppLocalizations.of(context).onlineTopSongsTitle,
            libraryGutter(context),
          ),
        if (loaded.rows.isNotEmpty)
          detailTrackRows(
            context,
            loaded.rows,
            listKey: listKey,
            numbered: !_artist,
            showAlbum: _key.kind != OnlineCardKind.album,
            onPlay: _playRow,
          ),
        for (final section in loaded.sections)
          ...onlineSectionSlivers(
            context,
            section,
            listKey: listKey,
            onPlay: (card) => _playInSection(section, card),
            maxListRows: _artist ? detailSectionRows : null,
            showPlays: _artist,
          ),
        DetailPagingFooter(
          loaded: loaded,
          installId: _installId,
          sourceName: widget.sourceName,
          onNearEnd: () =>
              ref.read(onlineDetailProvider(_key).notifier).loadMore(),
          onRetry: () =>
              unawaited(ref.read(onlineDetailProvider(_key).notifier).retry()),
        ),
        const SelectionInsetSliver(),
      ],
    );
  }
}
