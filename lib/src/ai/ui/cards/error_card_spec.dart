import 'package:flutter/widgets.dart' show IconData;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/output/chat_outcome.dart';

/// What an error card says and offers, for one [ChatCardKind]. Pure: no
/// widgets, so every row of the outcome table is tested by reading it.
class ErrorCardSpec {
  const ErrorCardSpec({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;
}

/// The words around an error card: the plugin and model it names.
class ErrorCardNames {
  const ErrorCardNames({
    required this.plugin,
    this.host,
    this.model,
    this.code = 'server',
  });

  /// The chat plugin's name, or the generic "Plugin" when it is gone.
  final String plugin;

  /// The host a network or permission card names, when known.
  final String? host;

  /// The model of the failed message.
  final String? model;

  /// The contract code shown on the generic card ("mã: server").
  final String code;
}

/// The card of [kind], or null for a kind that draws no error card
/// ([ChatCardKind.stopped], and [ChatCardKind.limitReached], which has its own
/// card). [countdown]: the card counts down to a retry, so its body speaks of
/// the countdown. [hasText]: the failed message kept some answer text; the
/// cut-off card only says "what was received stays above" when it did.
ErrorCardSpec? errorCardSpec(
  AppLocalizations l10n,
  ChatCardKind kind,
  ErrorCardNames names, {
  bool countdown = false,
  bool hasText = true,
}) {
  final plugin = names.plugin;
  final model = names.model ?? plugin;
  switch (kind) {
    case ChatCardKind.stopped:
    case ChatCardKind.limitReached:
      return null;
    case ChatCardKind.network:
      final host = names.host;
      return ErrorCardSpec(
        icon: KIcons.errorCircle,
        title: host == null
            ? l10n.aiChatErrNetworkTitleNoHost
            : l10n.aiChatErrNetworkTitle(host),
        body: l10n.aiChatErrNetworkBody,
      );
    case ChatCardKind.rateLimited:
      return ErrorCardSpec(
        icon: KIcons.duration,
        title: l10n.aiChatErrRateTitle(plugin),
        body: countdown
            ? l10n.aiChatErrRateBody
            : l10n.aiChatErrRateBodyNoClock,
      );
    case ChatCardKind.previousTurnBusy:
      return ErrorCardSpec(
        icon: KIcons.duration,
        title: l10n.aiChatErrBusyTitle,
        body: l10n.aiChatErrBusyBody,
      );
    case ChatCardKind.previousTurnStuck:
      return ErrorCardSpec(
        icon: KIcons.refresh,
        title: l10n.aiChatErrBusyStuckTitle,
        body: l10n.aiChatErrBusyStuckBody,
      );
    case ChatCardKind.badKey:
      return ErrorCardSpec(
        icon: KIcons.permission,
        title: l10n.aiChatErrKeyTitle(plugin),
        body: l10n.aiChatErrKeyBody,
      );
    case ChatCardKind.quota:
      return ErrorCardSpec(
        icon: KIcons.warning,
        title: l10n.aiChatErrQuotaTitle(plugin),
        body: l10n.aiChatErrQuotaBody,
      );
    case ChatCardKind.config:
    case ChatCardKind.needsConfig:
      return ErrorCardSpec(
        icon: KIcons.settings,
        title: l10n.aiChatErrConfigTitle(plugin),
        body: l10n.aiChatErrConfigBody,
      );
    case ChatCardKind.modelNotFound:
      final named = names.model;
      return ErrorCardSpec(
        icon: KIcons.warning,
        title: named == null
            ? l10n.aiChatErrModelGoneTitleNoModel
            : l10n.aiChatErrModelGoneTitle(named),
        body: l10n.aiChatErrModelGoneBody(plugin),
      );
    case ChatCardKind.contextLength:
      return ErrorCardSpec(
        icon: KIcons.warning,
        title: l10n.aiChatErrContextTitle,
        body: l10n.aiChatErrContextBody(model),
      );
    case ChatCardKind.tooLarge:
      return ErrorCardSpec(
        icon: KIcons.warning,
        title: l10n.aiChatErrTooLargeTitle,
        body: l10n.aiChatErrTooLargeBody,
      );
    case ChatCardKind.blocked:
      return ErrorCardSpec(
        icon: KIcons.cancel,
        title: l10n.aiChatErrBlockedTitle,
        body: l10n.aiChatErrBlockedBody(model),
      );
    case ChatCardKind.empty:
      return ErrorCardSpec(
        icon: KIcons.warning,
        title: l10n.aiChatErrEmptyTitle,
        body: l10n.aiChatErrEmptyBody(model),
      );
    case ChatCardKind.hostNotAllowed:
      // No host: only the plugin's first declared host is known here, and the
      // refused address is often one the user typed.
      return ErrorCardSpec(
        icon: KIcons.online,
        title: l10n.aiChatErrHostTitle,
        body: l10n.aiChatErrHostBody,
      );
    case ChatCardKind.pluginUpdated:
      return ErrorCardSpec(
        icon: KIcons.integrations,
        title: l10n.aiChatErrUpdatedTitle,
        body: l10n.aiChatErrUpdatedBody(plugin),
      );
    case ChatCardKind.pluginRemoved:
      return ErrorCardSpec(
        icon: KIcons.integrations,
        title: l10n.aiChatErrRemovedTitle,
        body: l10n.aiChatErrRemovedBody(plugin),
      );
    case ChatCardKind.pluginBroken:
      return ErrorCardSpec(
        icon: KIcons.warning,
        title: l10n.aiChatErrBrokenTitle,
        body: l10n.aiChatErrBrokenBody(plugin),
      );
    case ChatCardKind.timeout:
      return ErrorCardSpec(
        icon: KIcons.duration,
        title: l10n.aiChatErrTimeoutTitle,
        body: l10n.aiChatErrTimeoutBody(plugin),
      );
    case ChatCardKind.pluginError:
      return ErrorCardSpec(
        icon: KIcons.warning,
        title: l10n.aiChatErrCrashTitle,
        body: l10n.aiChatErrCrashBody(plugin),
      );
    case ChatCardKind.interrupted:
      return ErrorCardSpec(
        icon: KIcons.refresh,
        title: l10n.aiChatErrCutOffTitle,
        body: hasText
            ? l10n.aiChatErrCutOffBody
            : l10n.aiChatErrCutOffBodyEmpty,
      );
    case ChatCardKind.badRequest:
    case ChatCardKind.server:
      return ErrorCardSpec(
        icon: KIcons.warning,
        title: l10n.aiChatErrGenericTitle(plugin),
        body: l10n.aiChatErrGenericBody(names.code),
      );
  }
}
