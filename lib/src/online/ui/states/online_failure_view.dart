import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'online_icons.dart';

/// A whole-body state with [Thử lại]: the device is offline, or the source's
/// server does not answer. The page's own header stays above it.
class OnlineFailureView extends StatelessWidget {
  const OnlineFailureView.offline({super.key, required this.onRetry})
    : sourceName = null;

  const OnlineFailureView.serverDown({
    super.key,
    required String this.sourceName,
    required this.onRetry,
  });

  /// Null = the offline state.
  final String? sourceName;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final source = sourceName;
    // A live region: a screen reader is told when the skeleton becomes this.
    return Semantics(
      liveRegion: true,
      child: KEmpty(
        icon: source == null ? onlineOfflineIcon : onlineServerDownIcon,
        title: source == null
            ? l10n.onlineOfflineTitle
            : l10n.onlineServerDownTitle(source),
        message: source == null
            ? l10n.onlineOfflineMessage
            : l10n.onlineServerDownMessage,
        actions: [
          FilledButton.tonal(onPressed: onRetry, child: Text(l10n.onlineRetry)),
        ],
      ),
    );
  }
}
