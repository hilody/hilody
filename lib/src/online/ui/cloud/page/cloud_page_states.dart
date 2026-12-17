import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../cloud_kinds.dart';

/// Empty state shown when the user has no accounts configured for [kind].
class CloudEmptyAccountsView extends StatelessWidget {
  const CloudEmptyAccountsView({
    super.key,
    required this.kind,
    required this.onAddAccount,
  });

  final CloudKind kind;
  final VoidCallback onAddAccount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KEmpty(
      aboveDock: true,
      icon: kind.icon,
      title: l10n.cloudEmpty(kind.shortTitle),
      message: kind == CloudKind.subsonic
          ? l10n.cloudEmptySubsonicDesc
          : l10n.cloudEmptyWebdavDesc,
      actions: [
        FilledButton.icon(
          onPressed: onAddAccount,
          icon: const Icon(KIcons.add),
          label: Text(l10n.cloudAdd),
        ),
      ],
    );
  }
}

/// Whole-body offline view for a cloud page.
class CloudOfflineView extends StatelessWidget {
  const CloudOfflineView({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      child: KEmpty(
        aboveDock: true,
        icon: KIcons.offlineNetwork,
        title: l10n.cloudOfflineTitle,
        message: l10n.cloudOfflineMessage,
        actions: [KErrorAction(label: l10n.onlineRetry, onPressed: onRetry)],
      ),
    );
  }
}

/// Whole-body failure when the viewed account needs re-authentication.
class CloudNeedsLoginView extends StatelessWidget {
  const CloudNeedsLoginView({
    super.key,
    required this.accountName,
    required this.onSignIn,
  });

  final String accountName;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      child: KEmpty(
        aboveDock: true,
        icon: KIcons.serverUnreachable,
        title: l10n.cloudAccountNeedsLoginTitle(accountName),
        message: l10n.cloudAccountNeedsLoginMessage,
        actions: [KErrorAction(label: l10n.cloudSignIn, onPressed: onSignIn)],
      ),
    );
  }
}

/// Whole-body failure when the viewed account cannot be reached.
class CloudUnreachableView extends StatelessWidget {
  const CloudUnreachableView({
    super.key,
    required this.accountName,
    required this.onRetry,
  });

  final String accountName;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      child: KEmpty(
        aboveDock: true,
        icon: KIcons.serverUnreachable,
        title: l10n.cloudAccountUnreachableTitle(accountName),
        message: l10n.cloudAccountUnreachableMessage,
        actions: [KErrorAction(label: l10n.onlineRetry, onPressed: onRetry)],
      ),
    );
  }
}

/// Non-error inline notice shown above content (no action) or as a busy state
/// when the viewed server is busy ([onRetry] adds a retry action).
class CloudServerBusyNotice extends StatelessWidget {
  const CloudServerBusyNotice({
    super.key,
    required this.kind,
    required this.accountName,
    this.onRetry,
  });

  final CloudKind kind;
  final String accountName;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final gutter = libraryGutter(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
      child: KInlineNotice(
        icon: KIcons.duration,
        title: l10n.cloudServerBusyTitle(accountName),
        message: kind.primaryBrowseView == CloudBrowseView.library
            ? l10n.cloudServerBusyLibraryMessage
            : l10n.cloudServerBusyFolderMessage,
        actionLabel: onRetry == null ? null : l10n.onlineRetry,
        onAction: onRetry,
      ),
    );
  }
}
