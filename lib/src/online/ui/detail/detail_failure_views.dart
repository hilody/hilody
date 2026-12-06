import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/failure/online_failure.dart';
import '../source/tab_failure_view.dart';
import '../states/failure_style.dart';
import '../states/online_failure_band.dart';
import '../states/online_failure_view.dart';
import '../states/online_icons.dart';

/// The failure of the first page of an album, playlist or artist page, under
/// the header. [name] is what the page is called ("After Hours"): the gone view
/// and the retry view say it. [onRetry] tries the first page again; null
/// when nothing can: the band is shown alone, with no Thử lại.
class DetailFailedView extends StatelessWidget {
  const DetailFailedView({
    super.key,
    required this.failure,
    required this.name,
    required this.installId,
    required this.sourceName,
    required this.onRetry,
    this.retryAt,
    this.span,
  });

  final OnlineFailure failure;
  final String name;
  final String installId;
  final String sourceName;
  final VoidCallback? onRetry;
  final DateTime? retryAt;
  final Duration? span;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kind = failure.kind;
    final retry = onRetry;
    // Under a floating dock the message still sits in the middle.
    Widget centred(Widget child) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: child,
    );
    if (retry == null) {
      // Nothing can be tried again: the band alone, with no Thử lại.
      return _Strip(
        child: OnlineFailureBand(
          failure: failure,
          installId: installId,
          sourceName: sourceName,
          retryAt: retryAt,
          span: span,
        ),
      );
    }
    if (kind == OnlineFailureKind.gone) {
      // The server-down look with its own title and no second line.
      return centred(
        Semantics(
          liveRegion: true,
          child: KEmpty(
            icon: onlineServerDownIcon,
            title: l10n.onlineDetailGone(name, sourceName),
            actions: [
              FilledButton.tonal(
                onPressed: retry,
                child: Text(l10n.onlineRetry),
              ),
            ],
          ),
        ),
      );
    }
    if (kind == OnlineFailureKind.busy || kind == OnlineFailureKind.internal) {
      return centred(TabFailureView(tabTitle: name, onRetry: retry));
    }
    return switch (failureStyleOf(kind)) {
      OnlineFailureStyle.pluginMissing => const SizedBox.shrink(),
      OnlineFailureStyle.offline => centred(
        OnlineFailureView.offline(onRetry: retry),
      ),
      OnlineFailureStyle.serverDown => centred(
        OnlineFailureView.serverDown(sourceName: sourceName, onRetry: retry),
      ),
      _ => _Strip(
        child: OnlineFailureBand(
          failure: failure,
          installId: installId,
          sourceName: sourceName,
          retryAt: retryAt,
          span: span,
          onRetry: retry,
        ),
      ),
    };
  }
}

/// The strip of a missing setting (⧉ opens the plugin's settings).
class DetailNeedsConfigView extends StatelessWidget {
  const DetailNeedsConfigView({
    super.key,
    required this.installId,
    required this.sourceName,
    required this.fieldTitles,
  });

  final String installId;
  final String sourceName;
  final List<String> fieldTitles;

  @override
  Widget build(BuildContext context) => _Strip(
    child: OnlineFailureBand.needsConfig(
      installId: installId,
      sourceName: sourceName,
      fieldTitles: fieldTitles,
    ),
  );
}

class _Strip extends StatelessWidget {
  const _Strip({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.symmetric(
      horizontal: libraryGutter(context),
      vertical: KSpace.x2,
    ).copyWith(bottom: KSpace.x2 + MediaQuery.paddingOf(context).bottom),
    child: child,
  );
}
