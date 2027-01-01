import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/failure/online_failure.dart';
import '../../state/browse/browse_key.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/source_page_state.dart';
import '../states/failure_style.dart';
import '../states/first_page_states.dart' show aboveDock;
import '../states/gone_view.dart';
import '../states/online_failure_band.dart';
import '../states/online_failure_view.dart';
import '../states/results_skeleton.dart';
import 'tab_failure_view.dart';

/// Whether the offline or server-down view replaces the page, so the 🔍 of
/// the header has nothing to search. A busy source and the strips keep it.
bool sourcePageBlocksSearch(SourcePageState s) {
  switch (s) {
    case SourcePageFailed(:final failure):
      return switch (failure.kind) {
        OnlineFailureKind.busy => false,
        _ => switch (failureStyleOf(failure.kind)) {
          OnlineFailureStyle.offline || OnlineFailureStyle.serverDown => true,
          _ => false,
        },
      };
    case SourcePageReady() || SourcePageLoading() || SourcePageNeedsConfig():
      return false;
  }
}

/// Reading it never starts a run: the controller gates its own runs.
final sourcePageBlocksSearchProvider = Provider.autoDispose
    .family<bool, BrowseKey>(
      (ref, key) =>
          ref.watch(sourcePageProvider(key).select(sourcePageBlocksSearch)),
    );

/// A plugin-wide state that replaces the tabs: loading, a missing setting,
/// or a failed `home`. The header above it stays.
class SourcePageStateView extends ConsumerWidget {
  const SourcePageStateView({
    super.key,
    required this.pageKey,
    required this.sourceName,
    required this.state,
  });

  final BrowseKey pageKey;
  final String sourceName;
  final SourcePageState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final retry = ref.read(sourcePageProvider(pageKey).notifier).retry;
    Widget strip(OnlineFailureBand band) => SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: libraryGutter(context),
        vertical: KSpace.x2,
      ).copyWith(bottom: KSpace.x2 + MediaQuery.paddingOf(context).bottom),
      child: band,
    );
    switch (state) {
      case SourcePageLoading():
        return const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: ResultsSkeleton(),
        );
      case SourcePageNeedsConfig(:final fieldTitles):
        return strip(
          OnlineFailureBand.needsConfig(
            installId: pageKey.installId,
            sourceName: sourceName,
            fieldTitles: fieldTitles,
          ),
        );
      case SourcePageReady():
        return const SizedBox.shrink();
      case SourcePageFailed(:final failure, :final retryAt, :final span):
        final l10n = AppLocalizations.of(context);
        final refused = failure.kind == OnlineFailureKind.live
            ? null
            : refusedView(
                l10n,
                failure.kind,
                sourceName: sourceName,
                name: l10n.onlineDiscoverTab,
                onRetry: retry,
              );
        if (refused != null) return aboveDock(context, refused);
        // Busy keeps the header's search, and internal (unreadable settings,
        // abandoned home) has no strip with a retry: both get the retry view.
        if (failure.kind == OnlineFailureKind.busy ||
            failure.kind == OnlineFailureKind.internal) {
          return aboveDock(
            context,
            TabFailureView(tabTitle: l10n.onlineDiscoverTab, onRetry: retry),
          );
        }
        return switch (failureStyleOf(failure.kind)) {
          OnlineFailureStyle.pluginMissing => const SizedBox.shrink(),
          OnlineFailureStyle.offline => aboveDock(
            context,
            OnlineFailureView.offline(onRetry: retry),
          ),
          OnlineFailureStyle.serverDown => aboveDock(
            context,
            OnlineFailureView.serverDown(
              sourceName: sourceName,
              onRetry: retry,
            ),
          ),
          _ => strip(
            OnlineFailureBand(
              failure: failure,
              installId: pageKey.installId,
              sourceName: sourceName,
              retryAt: retryAt,
              span: span,
              onRetry: retry,
            ),
          ),
        };
    }
  }
}
