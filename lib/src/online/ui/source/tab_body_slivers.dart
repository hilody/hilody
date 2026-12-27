import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/selection/selection_inset.dart';
import '../../domain/contract/online_page.dart' show PageSection;
import '../../state/browse/tab_state.dart';
import '../../state/search/online_play.dart' show OnlineListKey, OnlinePlayPage;
import '../rows/online_section.dart' show PlayCard;
import '../see_all/section_opener.dart' show SectionOpen;
import 'flat_tab.dart';
import 'tab_failure_view.dart';
import 'tab_sections.dart';

/// What a page with lazy sections does for them: asks for the cards of the
/// section at an index when it is laid out, drops it when it is gone, and
/// retries it. A page without lazy sections passes none.
class LazyCallbacks {
  const LazyCallbacks({
    required this.onNeeded,
    required this.onGone,
    required this.onRetry,
  });

  final void Function(int section) onNeeded;
  final void Function(int section) onGone;
  final void Function(int section) onRetry;
}

/// The slivers of a loaded tab-like page: the refresh band, the sections or
/// the flat list, or [emptyMessage] centred when there is nothing to draw,
/// then the room under a selection bar. Without [lazy] a lazy section is not
/// drawn (its cards can never arrive).
///
/// [page] is the album, playlist or artist page the sections belong to (null:
/// none). [onSeeAll] opens the page behind the `›` of a section by its index.
/// [onLoadMore], given when a tab of sections stopped paging by itself, puts
/// a button at its end.
/// [title] names the page in the refresh band's text. The scroll view and its
/// storage key stay with the caller.
List<Widget> tabBodySlivers(
  BuildContext context,
  TabLoaded tab, {
  required OnlineListKey listKey,
  required OnlinePlayPage? page,
  required String installId,
  required String sourceName,
  required String title,
  required String emptyMessage,
  required PlayCard onPlay,
  required VoidCallback onPlayAll,
  required VoidCallback onShuffle,
  required VoidCallback onRetry,
  SectionOpen? onSeeAll,
  LazyCallbacks? lazy,
  VoidCallback? onLoadMore,
}) {
  final refresh = tab.refreshFailure;
  final body = switch (tab.content) {
    TabSections(:final sections) => [
      ..._sectionSlivers(
        context,
        tab,
        sections,
        listKey: listKey,
        page: page,
        onPlay: onPlay,
        onSeeAll: onSeeAll,
        lazy: lazy,
      ),
      // Only a tab that pages says so at its end.
      if (tab.seenNext.isNotEmpty)
        SliverToBoxAdapter(
          child: FlatTabFooter(
            tab: tab,
            installId: installId,
            sourceName: sourceName,
            onRetry: onRetry,
            onLoadMore: onLoadMore,
          ),
        ),
    ],
    TabFlat flat =>
      flat.cards.isEmpty && tab.next == null
          ? const <Widget>[]
          : flatTabSlivers(
              context,
              tab,
              flat,
              listKey: listKey,
              installId: installId,
              sourceName: sourceName,
              onPlay: onPlay,
              onPlayAll: onPlayAll,
              onShuffle: onShuffle,
              onRetry: onRetry,
            ),
  };
  return [
    if (refresh != null)
      refreshBandSliver(
        context,
        refresh,
        installId: installId,
        sourceName: sourceName,
        tabTitle: title,
        onRetry: onRetry,
        retryAt: tab.refreshRetryAt,
        span: tab.refreshSpan,
      ),
    if (body.isEmpty)
      SliverFillRemaining(
        hasScrollBody: true,
        child: KEmpty(
          aboveDock: true,
          icon: KIcons.musicOff,
          message: emptyMessage,
        ),
      )
    else
      ...body,
    if (body.isNotEmpty) const SelectionInsetSliver(),
  ];
}

List<Widget> _sectionSlivers(
  BuildContext context,
  TabLoaded tab,
  List<PageSection> sections, {
  required OnlineListKey listKey,
  required OnlinePlayPage? page,
  required PlayCard onPlay,
  required SectionOpen? onSeeAll,
  required LazyCallbacks? lazy,
}) {
  // Without lazy callbacks a lazy section is not drawn, so it cannot count
  // as content either; the others keep their index in the tab.
  final drawn = lazy == null
      ? [
          for (final s in sections)
            if (s.lazy == null) s,
        ]
      : sections;
  if (!sectionsHaveContent(drawn)) return const <Widget>[];
  return tabSectionSlivers(
    context,
    tab,
    sections,
    listKey: listKey,
    page: page,
    onPlay: onPlay,
    onSeeAll: onSeeAll,
    onNeeded: lazy?.onNeeded ?? (_) {},
    onGone: lazy?.onGone ?? (_) {},
    onRetry: lazy?.onRetry ?? (_) {},
    skipLazy: lazy == null,
  );
}
