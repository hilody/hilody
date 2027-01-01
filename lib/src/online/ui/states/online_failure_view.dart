import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/source_problems_provider.dart';
import 'online_icons.dart';

/// A whole-body state with [Thử lại]: the device is offline, the source's
/// server does not answer, or the source is busy with other work of the app. The page's own header stays above it.
class OnlineFailureView extends StatelessWidget {
  const OnlineFailureView.offline({super.key, required this.onRetry})
    : sourceName = null,
      installId = null,
      _busy = false;

  const OnlineFailureView.serverDown({
    super.key,
    required String this.sourceName,
    required this.onRetry,
    this.installId,
  }) : _busy = false;

  const OnlineFailureView.busy({
    super.key,
    required String this.sourceName,
    required this.onRetry,
  }) : installId = null,
       _busy = true;

  /// Null = the offline state.
  final String? sourceName;
  final VoidCallback onRetry;
  final bool _busy;

  /// Set to show what an extension attached to this install's pages.
  final String? installId;

  @override
  Widget build(BuildContext context) {
    final installId = this.installId;
    if (installId == null) return _frame(context, null);
    return Consumer(
      builder: (context, ref, _) => _frame(
        context,
        ref.watch(
          sourceProblemsProvider.select(
            (m) => m[(installId: installId, songId: null)],
          ),
        ),
      ),
    );
  }

  Widget _frame(BuildContext context, SourceProblem? problem) {
    final l10n = AppLocalizations.of(context);
    final source = sourceName;
    // A live region: a screen reader is told when the skeleton becomes this.
    return KEmpty(
      announce: true,
      icon: source == null ? onlineOfflineIcon : onlineServerDownIcon,
      title: problem != null
          ? problem.shortText(context)
          : source == null
          ? l10n.onlineOfflineTitle
          : _busy
          ? l10n.onlineBusyTitle(source)
          : l10n.onlineServerDownTitle(source),
      message: problem != null
          ? problem.text(context)
          : source == null
          ? l10n.onlineOfflineMessage
          : _busy
          ? l10n.onlineBusyMessage
          : l10n.onlineServerDownMessage,
      actions: [
        if (problem != null && problem.actionLabel != null)
          KErrorAction(
            label: problem.actionLabel!(context),
            onPressed: () => unawaited(problem.act(context, onRetry)),
          ),
        KErrorAction(label: l10n.onlineRetry, onPressed: onRetry),
      ],
    );
  }
}
