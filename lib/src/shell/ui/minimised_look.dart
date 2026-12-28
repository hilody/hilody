import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../screens/plugins/common/plugin_icon.dart';
import '../../screens/plugins/web/web_page_host.dart';
import '../state/chat_place.dart';
import '../state/minimised_items.dart';
import 'chat_host_shell.dart';

// How each kind of minimised thing looks, opens and closes, for the round
// button, its fan and its cards.

class MinimisedIcon extends StatelessWidget {
  const MinimisedIcon(this.item, {super.key, required this.dimension});

  final MinimisedItem item;
  final double dimension;

  @override
  Widget build(BuildContext context) {
    return switch (item.kind) {
      MinimisedKind.web => PluginIcon(
        installId: item.id,
        kind: PluginKind.streaming,
        dimension: dimension,
      ),
      MinimisedKind.chat => ChatMark(dimension: dimension),
    };
  }
}

/// The chat's [MinimisedIcon], which needs no item.
class ChatMark extends StatelessWidget {
  const ChatMark({super.key, required this.dimension});

  final double dimension;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: dimension,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.primary,
          shape: BoxShape.circle,
        ),
        child: Icon(
          KIcons.ai,
          size: dimension * 2 / 3,
          color: scheme.onPrimary,
        ),
      ),
    );
  }
}

/// What a minimised thing is called.
String minimisedName(AppLocalizations l10n, MinimisedItem item) =>
    item.name ?? l10n.appAiChat;

/// What is said of it besides its name; null when nothing is.
String? minimisedDetail(AppLocalizations l10n, MinimisedItem item) =>
    switch (item.status) {
      MinimisedStatus.gone => l10n.pluginsWebTapReload,
      MinimisedStatus.answering => l10n.appMinimisedAnswering,
      MinimisedStatus.needsUser => l10n.appMinimisedNeedsUser,
      MinimisedStatus.answered => l10n.appMinimisedAnswered,
      MinimisedStatus.failed => l10n.appMinimisedFailed,
      MinimisedStatus.idle => item.detail,
    };

/// What a screen reader is told of one minimised thing.
String minimisedLabel(AppLocalizations l10n, MinimisedItem item) {
  final name = minimisedName(l10n, item);
  final detail = minimisedDetail(l10n, item);
  return detail == null
      ? l10n.appMinimisedLabel(name)
      : l10n.appMinimisedLabelDetail(name, detail);
}

String minimisedCloseLabel(AppLocalizations l10n, MinimisedKind kind) =>
    switch (kind) {
      MinimisedKind.web => l10n.pluginsWebClosePage,
      MinimisedKind.chat => l10n.aiChatCloseMobile,
    };

/// What opening and closing need, taken while the context is under the web
/// page's host and the router: the cards' route is not below the host.
typedef MinimisedReach = ({
  WebPageHostState? host,
  GoRouter? router,
  ProviderContainer container,
});

MinimisedReach minimisedReachOf(BuildContext context) => (
  host: WebPageHost.maybeOf(context),
  router: GoRouter.maybeOf(context),
  container: ProviderScope.containerOf(context, listen: false),
);

/// [from] is the button's rectangle: the chat grows out of it, as the web page
/// does by itself.
void openMinimised(MinimisedReach reach, MinimisedKind kind, {Rect? from}) {
  switch (kind) {
    case MinimisedKind.web:
      if (reach.host case final host? when host.mounted) host.expand();
    case MinimisedKind.chat:
      if (reach.router case final router?) openChatPage(router, from: from);
  }
}

/// Ends the web page; puts the chat away, which keeps its conversation.
void closeMinimised(MinimisedReach reach, MinimisedKind kind) {
  switch (kind) {
    case MinimisedKind.web:
      if (reach.host case final host? when host.mounted) {
        unawaited(host.close());
      }
    case MinimisedKind.chat:
      reach.container.read(chatPlaceProvider.notifier).putAway();
  }
}
