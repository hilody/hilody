import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/web_view.dart';

/// What covers the page when the main frame did not load. A refused
/// certificate offers no way past it.
class WebErrorView extends StatelessWidget {
  const WebErrorView({
    super.key,
    required this.kind,
    required this.host,
    required this.offline,
    required this.onRetry,
    required this.onOpenBrowser,
    this.bottomInset = 0,
  });

  final WebErrorKind kind;
  final String host;

  /// The device has no network, whatever the engine called the failure.
  final bool offline;
  final VoidCallback onRetry;
  final VoidCallback onOpenBrowser;

  /// Kept free at the foot, under the floating pill.
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final certificate = kind == WebErrorKind.certificate;
    final noNetwork =
        kind == WebErrorKind.offline ||
        (offline && !certificate && kind != WebErrorKind.unavailable);
    final (icon, title, message) = switch (kind) {
      WebErrorKind.certificate => (
        KIcons.insecure,
        l10n.pluginsWebUnsafeTitle,
        l10n.pluginsWebUnsafeBody(host),
      ),
      _ when noNetwork => (
        KIcons.offlineNetwork,
        l10n.pluginsWebOfflineTitle,
        l10n.pluginsWebOfflineBody,
      ),
      WebErrorKind.unavailable => (
        KIcons.pageFailed,
        l10n.pluginsWebFailedTitle,
        l10n.pluginsWebUnavailableBody,
      ),
      _ => (
        KIcons.pageFailed,
        l10n.pluginsWebFailedTitle,
        l10n.pluginsWebFailedBody(host),
      ),
    };
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: KEmpty(
          announce: true,
          icon: icon,
          title: title,
          message: message,
          actions: [
            KErrorAction(label: l10n.pluginsRetry, onPressed: onRetry),
            if (!certificate)
              TextButton(
                onPressed: onOpenBrowser,
                child: Text(l10n.pluginsWebOpenBrowser),
              ),
          ],
        ),
      ),
    );
  }
}
