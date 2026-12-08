import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../state/paged/paged_page_controller.dart';
import '../../state/paged/paged_page_state.dart';
import '../../state/paged/paged_tab.dart';
import '../../state/search/online_play.dart' show OnlineListKey, OnlinePlayPage;
import '../detail/detail_failure_views.dart';
import '../see_all/section_opener.dart' show SectionOpen;
import '../rows/online_section.dart' show PlayCard;
import '../source/tab_body_slivers.dart';
import 'near_end_listener.dart';

/// What a paged page shows for each [PagedPageState]: [skeleton] while
/// loading, the needs-config strip, the failure views, or the loaded tab
/// (flat list with paging, or sections) under a [NearEndListener]. Shared by
/// the genre page and the more page; they own the header and the frame.
class PagedPageBody extends StatelessWidget {
  const PagedPageBody({
    super.key,
    required this.state,
    required this.controller,
    required this.title,
    required this.installId,
    required this.sourceName,
    required this.listKey,
    required this.page,
    required this.skeleton,
    required this.emptyMessage,
    required this.onPlay,
    required this.onPlayAll,
    required this.onShuffle,
    this.head,
    this.onSeeAll,
  });

  final PagedPageState state;
  final OnlinePagedPageController controller;

  /// The page's name in failure texts and the refresh band.
  final String title;
  final String installId;
  final String sourceName;
  final OnlineListKey listKey;

  /// The album, playlist or artist page this one was opened from (null:
  /// none); names the queue of a song played from a shelf.
  final OnlinePlayPage? page;

  /// The whole body while loading.
  final Widget skeleton;
  final String emptyMessage;
  final PlayCard onPlay;
  final VoidCallback onPlayAll;
  final VoidCallback onShuffle;

  /// A sliver-box line above the content once there is some (genre).
  final Widget? head;

  /// Opens the page behind a `›`; null draws none.
  final SectionOpen? onSeeAll;

  @override
  Widget build(BuildContext context) {
    void retry() => unawaited(controller.retry());
    return switch (state) {
      PagedPageLoading() => skeleton,
      PagedPageNeedsConfig(:final fieldTitles) => DetailNeedsConfigView(
        installId: installId,
        sourceName: sourceName,
        fieldTitles: fieldTitles,
      ),
      PagedPageFailed(
        :final failure,
        :final retryAt,
        :final span,
        :final retryable,
      ) =>
        DetailFailedView(
          failure: failure,
          name: title,
          installId: installId,
          sourceName: sourceName,
          retryAt: retryAt,
          span: span,
          // Nothing on the page can fix a script the install lacks: no
          // button (the "dữ liệu lạ" band offers the update check only).
          onRetry: retryable ? retry : null,
        ),
      PagedPageLoaded(:final tab) => NearEndListener(
        // Ignored while one loads, when none is left, and for sections.
        onNearEnd: controller.loadMore,
        child: CustomScrollView(
          slivers: [
            if (head != null && !pagedTabIsEmpty(tab))
              SliverToBoxAdapter(child: head),
            ...tabBodySlivers(
              context,
              tab,
              listKey: listKey,
              page: page,
              installId: installId,
              sourceName: sourceName,
              title: title,
              emptyMessage: emptyMessage,
              onPlay: onPlay,
              onPlayAll: onPlayAll,
              onShuffle: onShuffle,
              onRetry: retry,
              onSeeAll: onSeeAll,
            ),
          ],
        ),
      ),
    };
  }
}
