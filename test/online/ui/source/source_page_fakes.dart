import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/browse/source_page_controller.dart';
import 'package:hilody/src/online/state/browse/source_page_state.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart';
import 'package:hilody/src/online/state/search/online_play.dart';

import '../results_test_support.dart';
import 'source_page_support.dart' show pageKey;

/// A source page that shows what a test gives it and records what the tab
/// asks of it.
class FakePage extends SourcePageController {
  FakePage(this.initial) : super(pageKey);

  final SourcePageState initial;
  final lazyAsked = <int>[];
  final lazyDropped = <int>[];
  int retries = 0;
  int loadMores = 0;

  /// The tab each retry / load-more named (`null` = the selected one).
  final retryTabs = <int?>[];
  final loadMoreTabs = <int?>[];

  @override
  SourcePageState build() => initial;

  @override
  void requestLazy(int tab, int section) => lazyAsked.add(section);

  @override
  void dropLazy(int tab, int section) => lazyDropped.add(section);

  @override
  void retry([int? tab]) {
    retries++;
    retryTabs.add(tab);
  }

  @override
  void loadMore([int? tab]) {
    loadMores++;
    loadMoreTabs.add(tab);
  }

  void emit(TabState tab) => state = (state as SourcePageReady).withTab(0, tab);
}

/// A play action that also remembers the shuffle flag.
class BrowsePlay extends FakePlay {
  final shuffles = <bool>[];

  @override
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int? tapped, {
    bool shuffle = false,
    OnlinePlayPage? page,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
    bool Function()? cancelled,
  }) {
    shuffles.add(shuffle);
    return super.playFrom(
      installId,
      sourceName,
      cards,
      tapped,
      shuffle: shuffle,
      page: page,
      onUpserted: onUpserted,
    );
  }
}
