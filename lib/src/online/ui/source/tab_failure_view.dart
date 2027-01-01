import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/failure/online_failure.dart';
import '../states/failure_style.dart';
import '../states/first_page_states.dart' show aboveDock;
import '../states/gone_view.dart';
import '../states/online_failure_band.dart';
import '../states/online_icons.dart';

/// A tab whose own script failed: the message sits inside the tab, the other
/// tabs stay usable. A live region, so a screen reader hears it appear.
/// [message] is the line under the title; null draws the title alone (the
/// page-wide failure, where there are no other tabs to point to).
class TabFailureView extends StatelessWidget {
  const TabFailureView({
    super.key,
    required this.tabTitle,
    this.message,
    required this.onRetry,
  });

  final String tabTitle;
  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KEmpty(
      announce: true,
      icon: onlineServerDownIcon,
      title: l10n.onlineTabFailedTitle(tabTitle),
      message: message,
      actions: [KErrorAction(label: l10n.onlineRetry, onPressed: onRetry)],
    );
  }
}

/// A strip above or at the top of a tab panel, inset like the page content.
Widget tabBandSliver(BuildContext context, Widget band) => SliverToBoxAdapter(
  child: Padding(
    padding: EdgeInsets.symmetric(
      horizontal: libraryGutter(context),
      vertical: KSpace.x2,
    ),
    child: band,
  ),
);

/// The band of a failed reload whose content stays below it: one line, or
/// for a pause the full text that says the content is from before.
Widget refreshBandSliver(
  BuildContext context,
  OnlineFailure failure, {
  required String installId,
  required String sourceName,
  required String tabTitle,
  required VoidCallback onRetry,
  required DateTime? retryAt,
  required Duration? span,
}) => tabBandSliver(
  context,
  OnlineFailureBand(
    compact: failureStyleOf(failure.kind) != OnlineFailureStyle.rateLimited,
    hasContent: true,
    compactMessage: AppLocalizations.of(context)
        .onlineTabRefreshFailed(tabTitle),
    failure: failure,
    retryAt: retryAt,
    span: span,
    installId: installId,
    sourceName: sourceName,
    onRetry: onRetry,
  ),
);

/// The slivers of a tab whose script failed: a pause (rate limit) is a band
/// at the top, any other failure fills the tab with [TabFailureView].
List<Widget> tabFailedSlivers(
  BuildContext context, {
  required OnlineFailure failure,
  required DateTime? retryAt,
  required Duration? span,
  required String tabTitle,
  required String installId,
  required String sourceName,
  required VoidCallback onRetry,
}) {
  if (failureStyleOf(failure.kind) == OnlineFailureStyle.rateLimited) {
    return [
      tabBandSliver(
        context,
        OnlineFailureBand(
          failure: failure,
          installId: installId,
          sourceName: sourceName,
          retryAt: retryAt,
          span: span,
          onRetry: onRetry,
        ),
      ),
    ];
  }
  final refused = failure.kind == OnlineFailureKind.restricted
      ? null
      : refusedView(
          AppLocalizations.of(context),
          failure.kind,
          sourceName: sourceName,
          name: tabTitle,
          onRetry: onRetry,
        );
  return [
    SliverFillRemaining(
      hasScrollBody: true,
      child: aboveDock(
        context,
        refused ??
            TabFailureView(
              tabTitle: tabTitle,
              message: failure.kind == OnlineFailureKind.busy
                  ? AppLocalizations.of(context).onlineBusyMessage
                  : AppLocalizations.of(context)
                        .onlineTabFailedMessage(sourceName),
              onRetry: onRetry,
            ),
      ),
    ),
  ];
}
