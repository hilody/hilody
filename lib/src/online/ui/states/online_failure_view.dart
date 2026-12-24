import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'online_icons.dart';

/// A whole-body state with [Thử lại]: the device is offline, the source's
/// server does not answer, or the source is busy with other work of the app. The page's own header stays above it.
class OnlineFailureView extends StatelessWidget {
  const OnlineFailureView.offline({super.key, required this.onRetry})
    : sourceName = null,
      _busy = false;

  const OnlineFailureView.serverDown({
    super.key,
    required String this.sourceName,
    required this.onRetry,
  }) : _busy = false;

  const OnlineFailureView.busy({
    super.key,
    required String this.sourceName,
    required this.onRetry,
  }) : _busy = true;

  /// Null = the offline state.
  final String? sourceName;
  final VoidCallback onRetry;
  final bool _busy;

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
            : _busy
            ? l10n.onlineBusyTitle(source)
            : l10n.onlineServerDownTitle(source),
        message: source == null
            ? l10n.onlineOfflineMessage
            : _busy
            ? l10n.onlineBusyMessage
            : l10n.onlineServerDownMessage,
        actions: [KErrorAction(label: l10n.onlineRetry, onPressed: onRetry)],
      ),
    );
  }
}
