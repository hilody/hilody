import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

// reuse-ok: ui-no-data: RunCancel, to stop the radio run
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../state/browse/browse_queue.dart' show browseListRows;
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_queue.dart';
import '../../state/detail/detail_state.dart';
import '../../state/search/online_play.dart' show DetailListKey, OnlinePlayPage;
import '../../state/search/play_queue_cards.dart';
import '../../state/see_all/see_all_ref.dart';
import '../menus/online_menu_actions.dart';
import '../see_all/section_opener.dart';
import '../search/play_feedback.dart';

/// What the detail body does when a row or a hero button is pressed: play a
/// queue on the page's list, start a radio, play all. The state class gives
/// the page's key, loaded state and source name.
mixin DetailBodyPlay<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  DetailKey get detailKey;
  DetailLoaded get loadedDetail;
  String get detailSourceName;

  /// Picks the track shuffle starts at; a test gives a seeded one.
  math.Random? get detailRandom;

  String get installId => detailKey.browse.installId;
  bool get isArtistPage => detailKey.kind == OnlineCardKind.artist;

  /// Ends the radio run with the page.
  final _radioCancel = RunCancel();

  @override
  void dispose() {
    _radioCancel.cancel();
    super.dispose();
  }

  OnlineMenuActions get menuActions => OnlineMenuActions(
    ProviderScope.containerOf(context, listen: false),
    installId,
  );

  /// The page itself, as the name of what it plays.
  OnlinePlayPage get playPage =>
      (kind: detailKey.kind, title: loadedDetail.header.title);

  /// Plays [index] of [queue] on this page's list; null = from the first, no
  /// song chosen.
  void playAt(List<OnlineCard> queue, int? index, {bool shuffle = false}) {
    final first = index ?? 0;
    if (first < 0 || first >= queue.length) return;
    playOnlineCard(
      context,
      ref,
      installId: installId,
      listKey: DetailListKey(detailKey),
      sourceName: detailSourceName,
      queue: queue,
      index: index,
      shuffle: shuffle,
      page: playPage,
      mounted: () => mounted,
    );
  }

  void playRow(OnlineCard card) {
    final queue = detailRowQueue(loadedDetail);
    playAt(queue, indexOfCard(queue, card));
  }

  /// A tap inside a section plays the section's shown tracks.
  void playInSection(PageSection section, OnlineCard card) {
    final shown = section.layout == SectionLayout.list && isArtistPage
        ? section.cards.take(browseListRows)
        : section.cards;
    final queue = [
      for (final c in shown)
        if (c.kind == OnlineCardKind.track) c,
    ];
    playAt(queue, indexOfCard(queue, card));
  }

  void startRadio(OnlineCard seed) => unawaited(
    menuActions.radio(context, seed, detailSourceName, cancel: _radioCancel),
  );

  /// Opens the page behind the `›` of a section of this page.
  SectionOpen get openSection => sectionOpener(
    context,
    installId,
    (section) => DetailSeeAll(detailKey.kind, detailKey.id, section),
    ownArtist: isArtistPage ? detailKey.id : null,
    owner: (kind: playPage.kind, name: playPage.title),
  );

  void playAll({required bool shuffle}) {
    final queue = detailPlayAll(detailKey, loadedDetail);
    if (queue.isEmpty) return;
    playAt(
      queue,
      shuffle ? (detailRandom ?? math.Random()).nextInt(queue.length) : null,
      shuffle: shuffle,
    );
  }
}
