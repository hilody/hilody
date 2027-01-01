import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/failure/online_failure.dart';
import '../../state/search/online_search_controller.dart' show SearchKey;
import '../../state/search/online_search_state.dart';
import 'failure_style.dart';
import 'no_results_view.dart';
import 'online_failure_band.dart';
import 'online_failure_view.dart';
import 'results_skeleton.dart';

/// Whether the "Kết quả cho “…”" heading is drawn: not for an empty answer
/// or for no network, where the page is one message. A chip that answered
/// nothing ([chipChosen]) keeps the heading and the chips above its message.
bool showsResultsHeading(OnlineSearchView view, {bool chipChosen = false}) =>
    switch (view) {
      SearchLoading() || SearchResults() => true,
      SearchEmpty() => chipChosen,
      SearchFailed(:final failure) => switch (failureStyleOf(failure.kind)) {
        OnlineFailureStyle.offline || OnlineFailureStyle.pluginMissing => false,
        _ => true,
      },
    };

/// [child] kept clear of the floating dock. Not around a `KEmpty(aboveDock: true)`.
Widget aboveDock(BuildContext context, Widget child) => Padding(
  padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
  child: child,
);

/// One whole-body sliver centred above a floating dock. It is as tall as the
/// room left under the slivers before it (never more, so the page does not
/// scroll by the heading's height) and grows when [child] is taller. Built on
/// the viewport and the preceding extent (so it must be the last sliver of the
/// scroll view: its minimum height assumes nothing follows), not on intrinsics, because the views
/// hold layout builders.
Widget fillSliver(BuildContext context, Widget child) {
  final body = aboveDock(context, Center(child: child));
  return SliverLayoutBuilder(
    builder: (context, constraints) {
      final room =
          constraints.viewportMainAxisExtent -
          constraints.precedingScrollExtent;
      return SliverToBoxAdapter(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: room < 0 ? 0 : room),
          child: body,
        ),
      );
    },
  );
}

/// The slivers below the heading for a first page that has no rows: the
/// skeleton, the empty answer or a failure. Rows come from the results body.
List<Widget> firstPageSlivers(
  BuildContext context,
  OnlineSearchView view, {
  required SearchKey searchKey,
  required String sourceName,
  required VoidCallback onRetry,
  bool chipChosen = false,
}) {
  switch (view) {
    case SearchResults():
      return const [];
    case SearchLoading():
      return const [SliverToBoxAdapter(child: ResultsSkeleton())];
    case SearchEmpty():
      return [
        fillSliver(
          context,
          NoResultsView(
            sourceName: sourceName,
            query: searchKey.query,
            withHint: !chipChosen,
          ),
        ),
      ];
    case SearchFailed(:final failure, :final retryAt, :final span):
      return failureSlivers(
        context,
        failure,
        installId: searchKey.installId,
        sourceName: sourceName,
        retryAt: retryAt,
        span: span,
        onRetry: onRetry,
      );
  }
}

/// The view of a failed first page, shared by search and the link page:
/// offline, server down and busy fill the body, a plugin that is gone draws
/// nothing (the page leaves), anything else is the band under the heading.
List<Widget> failureSlivers(
  BuildContext context,
  OnlineFailure failure, {
  required String installId,
  required String sourceName,
  required DateTime? retryAt,
  required Duration? span,
  required VoidCallback onRetry,
}) {
  return switch (failureStyleOf(failure.kind)) {
    OnlineFailureStyle.offline => [
      fillSliver(context, OnlineFailureView.offline(onRetry: onRetry)),
    ],
    OnlineFailureStyle.serverDown => [
      fillSliver(
        context,
        OnlineFailureView.serverDown(
          sourceName: sourceName,
          installId: problemInstallId(failure, installId),
          onRetry: onRetry,
        ),
      ),
    ],
    OnlineFailureStyle.busy => [
      fillSliver(
        context,
        OnlineFailureView.busy(sourceName: sourceName, onRetry: onRetry),
      ),
    ],
    // The page leaves (the body does that); nothing to draw meanwhile.
    OnlineFailureStyle.pluginMissing => const [],
    _ => [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
        sliver: SliverToBoxAdapter(
          child: OnlineFailureBand(
            failure: failure,
            installId: installId,
            sourceName: sourceName,
            retryAt: retryAt,
            span: span,
            onRetry: onRetry,
          ),
        ),
      ),
    ],
  };
}

/// The page that failed under kept rows is a 429: the strip goes on top of
/// them, as the mockup draws it, and the footer keeps counting down.
bool pagingBandOnTop(SearchResults results) {
  final paging = results.paging;
  return paging is PagingFailed &&
      failureStyleOf(paging.failure.kind) == OnlineFailureStyle.rateLimited;
}

/// The strip of [pagingBandOnTop]; call only when that is true.
Widget pagingBandSliver(
  BuildContext context,
  SearchResults results, {
  required SearchKey searchKey,
  required String sourceName,
  required VoidCallback onRetry,
}) {
  final paging = results.paging as PagingFailed;
  return SliverPadding(
    padding: EdgeInsets.fromLTRB(
      libraryGutter(context),
      0,
      libraryGutter(context),
      KSpace.x3,
    ),
    sliver: SliverToBoxAdapter(
      child: OnlineFailureBand(
        failure: paging.failure,
        installId: searchKey.installId,
        sourceName: sourceName,
        retryAt: paging.retryAt,
        span: paging.span,
        hasContent: true,
        onRetry: onRetry,
      ),
    ),
  );
}
