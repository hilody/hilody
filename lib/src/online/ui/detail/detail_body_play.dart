import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_queue.dart';
import '../../state/detail/detail_state.dart';
import '../../state/search/online_play.dart' show DetailListKey;
import '../../state/search/play_queue_cards.dart';
import '../menus/online_menu_actions.dart';
import '../search/play_feedback.dart';

/// Rows of a `list` section an artist page shows: the mockup draws five.
const int detailSectionRows = 5;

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

  /// Plays [index] of [queue] on this page's list.
  void playAt(List<OnlineCard> queue, int index, {bool shuffle = false}) {
    if (index < 0 || index >= queue.length) return;
    playOnlineCard(
      context,
      ref,
      installId: installId,
      listKey: DetailListKey(detailKey),
      sourceName: detailSourceName,
      queue: queue,
      index: index,
      shuffle: shuffle,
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
        ? section.cards.take(detailSectionRows)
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

  void playAll({required bool shuffle}) {
    final queue = detailPlayAll(detailKey, loadedDetail);
    if (queue.isEmpty) return;
    playAt(
      queue,
      shuffle ? (detailRandom ?? math.Random()).nextInt(queue.length) : 0,
      shuffle: shuffle,
    );
  }
}
