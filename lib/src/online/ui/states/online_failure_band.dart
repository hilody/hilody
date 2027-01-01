import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/plugin_page_location.dart';
import '../../../plugins/state/source_problems_provider.dart';
import '../../../plugins/state/web_session_provider.dart';
import '../../domain/failure/online_failure.dart';
import 'failure_style.dart';
import 'online_clock.dart';
import 'online_icons.dart';
import 'online_plugin_links.dart';
import 'rate_length.dart';
import '../../../foundation/format/duration_clock.dart';

/// A failure of a source as a strip: needs-config (⧉ opens the plugin's
/// settings), 429 (countdown to [retryAt], or an enabled retry when the end
/// is unknown), unreadable data ([Kiểm tra cập nhật]). [compact] is the
/// footer under kept rows: the title only, same action, no second line.
///
/// [retryAt] comes from the state; the strip never works it out.
class OnlineFailureBand extends ConsumerWidget {
  const OnlineFailureBand({
    super.key,
    required this.failure,
    required this.installId,
    required this.sourceName,
    this.retryAt,
    this.span,
    this.hasContent = false,
    this.onRetry,
    this.compact = false,
    this.compactMessage,
  });

  /// The needs-config strip of a source whose required fields [fieldTitles]
  /// are empty (no run needed).
  OnlineFailureBand.needsConfig({
    Key? key,
    required String installId,
    required String sourceName,
    required List<String> fieldTitles,
  }) : this(
         key: key,
         failure: OnlineFailure(
           OnlineFailureKind.needsConfig,
           fieldTitles: fieldTitles,
         ),
         installId: installId,
         sourceName: sourceName,
       );

  final OnlineFailure failure;
  final String installId;
  final String sourceName;
  final DateTime? retryAt;

  /// Length of the pause when it began, from the state (the title keeps it).
  final Duration? span;

  /// Rows are shown under the strip: a 429 then says so.
  final bool hasContent;

  /// The retry of the failed load; null for the strips that have none.
  final VoidCallback? onRetry;
  final bool compact;

  /// The one line of a compact strip for any failure but a pause, with the
  /// error icon and [Thử lại] ("Không làm mới được …"). Null keeps the
  /// failure's own title.
  final String? compactMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final failure = this.failure;
    final source = sourceName;
    final style = failureStyleOf(failure.kind);
    final retryAt = this.retryAt;
    final span = this.span;
    final timed =
        style == OnlineFailureStyle.rateLimited &&
        retryAt != null &&
        span != null;

    final IconData icon;
    String title;
    String? message;
    switch (style) {
      case OnlineFailureStyle.needsConfig:
        icon = onlineErrorIcon;
        final fields = failure.fieldTitles;
        title = fields.isEmpty
            ? l10n.pluginsPageNeedsConfigTitle(source)
            : l10n.onlineNeedsConfigTitle(fields.join(', '));
        message = failure.kind == OnlineFailureKind.needsConfig
            ? l10n.onlineNeedsConfigMessage(source)
            : l10n.onlineAuthRefusedMessage(source);
      case OnlineFailureStyle.rateLimited:
        icon = onlineRateLimitedIcon;
        title = timed
            ? l10n.onlineRateLimitedTitle(rateLengthText(l10n, span))
            : l10n.onlineRateLimitedNoTime;
        if (hasContent) message = l10n.onlineRateLimitedMessage;
      case OnlineFailureStyle.invalid:
        icon = onlineErrorIcon;
        title = l10n.onlineInvalidDataTitle(source);
        message = l10n.onlineInvalidDataMessage;
      case OnlineFailureStyle.offline:
        icon = onlineOfflineIcon;
        title = l10n.onlineOfflineTitle;
        message = l10n.onlineOfflineMessage;
      case OnlineFailureStyle.insecure:
        icon = onlineErrorIcon;
        title = l10n.onlineInsecureTitle(source);
        message = l10n.onlineInsecureMessage;
      case OnlineFailureStyle.busy:
        icon = onlineServerDownIcon;
        title = l10n.onlineBusyTitle(source);
        message = l10n.onlineBusyMessage;
      case OnlineFailureStyle.serverDown:
      case OnlineFailureStyle.pluginMissing:
        icon = onlineServerDownIcon;
        title = l10n.onlineServerDownTitle(source);
        message = l10n.onlineServerDownMessage;
    }

    final problemId = problemInstallId(failure, installId);
    final problem = problemId == null
        ? null
        : ref.watch(
            sourceProblemsProvider.select(
              (m) => m[(installId: problemId, songId: null)],
            ),
          );
    if (problem != null) {
      title = problem.shortText(context);
      message = problem.text(context);
    }

    final needsConfig = style == OnlineFailureStyle.needsConfig;
    final custom =
        compact &&
        compactMessage != null &&
        !needsConfig &&
        style != OnlineFailureStyle.rateLimited;
    final invalid = style == OnlineFailureStyle.invalid && !custom;
    final onRetry = this.onRetry;
    final String? actionLabel = needsConfig
        ? null
        : invalid
        ? l10n.onlineCheckUpdates
        : onRetry == null
        ? null
        : l10n.onlineRetry;
    final VoidCallback? onAction = needsConfig
        ? null
        : invalid
        ? () => context.push(onlinePluginStoreLocation)
        : onRetry;
    // The footer under kept rows has no frame above it to offer the action.
    final own = compact && problem?.actionLabel != null ? problem : null;
    return KInlineNotice(
      tone: KInlineNoticeTone.error,
      icon: custom ? onlineErrorIcon : icon,
      title: compact ? null : title,
      // An extension's words win over the caller's compact line.
      message: problem != null
          ? (compact ? title : message!)
          : custom
          ? compactMessage!
          : (compact ? title : (message ?? '')),
      actionLabel: own != null ? own.actionLabel!(context) : actionLabel,
      onAction: own != null
          ? () => unawaited(own.act(context, onRetry))
          : onAction,
      secondaryActionLabel: own != null ? actionLabel : null,
      onSecondaryAction: own != null ? onAction : null,
      iconAction: needsConfig
          ? KInlineNoticeIconAction(
              icon: KIcons.openInNew,
              label: l10n.onlineOpenPluginSettings,
              // Allowed to use the sign-in: the switch is at the top.
              onPressed: () => context.push(
                pluginPageLocation(
                  installId,
                  section: ref.read(webSessionProvider).containsKey(installId)
                      ? null
                      : pluginPageConfigSection,
                ),
              ),
            )
          : null,
      retryAt: timed && actionLabel != null ? retryAt : null,
      retryLabelOf: (left) =>
          l10n.onlineRetryIn(formatClock(left, roundUp: true)),
      readyAnnouncement: l10n.onlineRetryReady,
      retryNow: ref.read(onlineClockProvider),
    );
  }
}
