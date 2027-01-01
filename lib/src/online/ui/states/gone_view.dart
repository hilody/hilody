import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/failure/online_failure.dart';
import 'online_icons.dart';

/// The source understood the link or page but the item is gone from its site:
/// the server-down look with its own [title], no second line, no store button
/// (the plugin is installed), and Thử lại. Shared by the pasted-link page and
/// the album, playlist and artist pages.
class GoneView extends StatelessWidget {
  const GoneView({
    super.key,
    required this.title,
    this.message,
    required this.onRetry,
  });

  final String title;

  /// The line that explains a page the source will not open.
  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => KEmpty(
    announce: true,
    icon: onlineServerDownIcon,
    title: title,
    message: message,
    actions: [
      KErrorAction(
        label: AppLocalizations.of(context).onlineRetry,
        onPressed: onRetry,
      ),
    ],
  );
}

/// The [GoneView] of a page the source will not open for this user, or that
/// is live now; null for any other failure. [name] is what the page is called,
/// null for a pasted link.
GoneView? refusedView(
  AppLocalizations l10n,
  OnlineFailureKind kind, {
  required String sourceName,
  required String? name,
  required VoidCallback onRetry,
}) {
  final restricted = kind == OnlineFailureKind.restricted;
  if (!restricted && kind != OnlineFailureKind.live) return null;
  return GoneView(
    title: restricted
        ? name == null
              ? l10n.onlineLinkRestricted(sourceName)
              : l10n.onlineDetailRestricted(name, sourceName)
        : name == null
        ? l10n.onlineLinkLive
        : l10n.onlineDetailLive(name),
    message: !restricted
        ? l10n.onlineLiveHint
        : name == null
        ? null
        : l10n.onlineRestrictedHint,
    onRetry: onRetry,
  );
}
