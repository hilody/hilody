import 'dart:async';

import 'package:hilody_source_api/hilody_source_api.dart' show SourceError;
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
      title: l10n.cloudEmpty(kind.shortTitle(context)),
      message: kind.entry.emptyText(context),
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
    return KEmpty(
      announce: true,
      aboveDock: true,
      icon: KIcons.offlineNetwork,
      title: l10n.cloudOfflineTitle,
      message: l10n.cloudOfflineMessage,
      actions: [KErrorAction(label: l10n.onlineRetry, onPressed: onRetry)],
    );
  }
}

/// Whole-body failure when the viewed account needs re-authentication.
class CloudNeedsLoginView extends StatelessWidget {
  const CloudNeedsLoginView({
    super.key,
    required this.kind,
    required this.accountName,
    required this.onSignIn,
  });

  final CloudKind kind;
  final String accountName;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KEmpty(
      announce: true,
      aboveDock: true,
      icon: KIcons.serverUnreachable,
      title: l10n.cloudAccountNeedsLoginTitle(accountName),
      message:
          kind.entry.needsLoginText?.call(context) ??
          l10n.cloudAccountNeedsLoginMessage,
      actions: [KErrorAction(label: l10n.cloudSignIn, onPressed: onSignIn)],
    );
  }
}

/// Whole-body failure when the viewed account cannot be reached.
class CloudUnreachableView extends StatelessWidget {
  const CloudUnreachableView({
    super.key,
    required this.accountName,
    required this.onRetry,
    this.error,
  });

  final String accountName;

  /// Null when a retry cannot do anything.
  final VoidCallback? onRetry;
  final SourceError? error;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final keyring = error?.loginStoreUnavailable ?? false;
    return KEmpty(
      announce: true,
      aboveDock: true,
      icon: keyring ? KIcons.lockClosed : KIcons.serverUnreachable,
      title: keyring
          ? l10n.cloudKeyringTitle
          : l10n.cloudAccountUnreachableTitle(accountName),
      message: keyring
          ? l10n.cloudKeyringMessage
          : l10n.cloudAccountUnreachableMessage,
      actions: [
        if (onRetry case final retry?)
          KErrorAction(label: l10n.onlineRetry, onPressed: retry),
      ],
    );
  }
}

/// Non-error inline notice shown above content or where content would be when
/// the viewed server is busy. Never shows an action button.
class CloudServerBusyNotice extends StatelessWidget {
  const CloudServerBusyNotice({
    super.key,
    required this.kind,
    required this.accountName,
  });

  final CloudKind kind;
  final String accountName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final gutter = libraryGutter(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
      child: KInlineNotice(
        icon: KIcons.duration,
        title: l10n.cloudServerBusyTitle(accountName),
        message: kind.traits.browseView == CloudBrowseView.library
            ? l10n.cloudServerBusyLibraryMessage
            : l10n.cloudServerBusyFolderMessage,
      ),
    );
  }
}

/// Pull-to-refreshable busy state when no content has loaded yet.
///
/// Renders [CloudServerBusyNotice] at the top (when [showNotice] is true)
/// inside an always-scrollable [RefreshIndicator] so pull-to-refresh works even
/// with no items and no retry button.
class CloudServerBusyView extends StatelessWidget {
  const CloudServerBusyView({
    super.key,
    required this.kind,
    required this.accountName,
    required this.onRefresh,
    this.showNotice = true,
  });

  final CloudKind kind;
  final String accountName;
  final Future<void> Function() onRefresh;
  final bool showNotice;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (showNotice)
            SliverToBoxAdapter(
              child: CloudServerBusyNotice(
                kind: kind,
                accountName: accountName,
              ),
            ),
          const SliverFillRemaining(
            hasScrollBody: false,
            child: SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Schedules at most one automatic [onReload] after [retryAfter] (capped at
/// [maxDelay], matching the host limiter's maximum pause) when a surface is
/// busy with no content yet.
///
/// Stays mounted across the reload's loading phase so a second busy answer
/// does not loop. Resets when content loads or [scopeKey] changes, and cancels
/// its timer on dispose.
class CloudBusyAutoReloader extends StatefulWidget {
  const CloudBusyAutoReloader({
    super.key,
    required this.busy,
    required this.hasContent,
    required this.retryAfter,
    required this.scopeKey,
    required this.onReload,
    required this.child,
  });

  /// Matches `HostLimiter.maxBackoff`.
  static const Duration maxDelay = Duration(minutes: 5);

  /// Fallback delay when a 429/503 answer omits `Retry-After`, matching
  /// `HostLimiter.firstBackoff`.
  static const Duration defaultDelay = Duration(seconds: 2);

  final bool busy;
  final bool hasContent;
  final Duration? retryAfter;
  final Object? scopeKey;
  final VoidCallback onReload;
  final Widget child;

  @override
  State<CloudBusyAutoReloader> createState() => _CloudBusyAutoReloaderState();
}

class _CloudBusyAutoReloaderState extends State<CloudBusyAutoReloader> {
  Timer? _timer;
  bool _reloaded = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(CloudBusyAutoReloader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scopeKey != widget.scopeKey) {
      _cancel();
      _reloaded = false;
    } else if (widget.hasContent) {
      _cancel();
      _reloaded = false;
    }
    _sync();
  }

  void _sync() {
    if (!widget.busy || widget.hasContent) {
      _cancel();
      return;
    }
    if (_reloaded || _timer != null) return;
    final raw = widget.retryAfter ?? CloudBusyAutoReloader.defaultDelay;
    final delay = raw > CloudBusyAutoReloader.maxDelay
        ? CloudBusyAutoReloader.maxDelay
        : (raw < Duration.zero ? Duration.zero : raw);
    _timer = Timer(delay, () {
      _timer = null;
      if (!mounted) return;
      _reloaded = true;
      widget.onReload();
    });
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
