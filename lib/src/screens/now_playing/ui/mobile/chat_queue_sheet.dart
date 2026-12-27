import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../library/ui/menus/navigate_after.dart';
import '../../../../playback/state/now_playing_panel.dart';
import '../queue_host.dart';
import '../queue_panel.dart';

/// Keep the conversation on its route while browsing the queue.
/// [beforeNavigate] replaces leaving the chat before a "Go to", for a host
/// with other pages to leave.
Future<void> showChatQueueSheet(
  BuildContext context, {
  LeavePages? beforeNavigate,
}) => showKSheet<void>(
  context,
  fixedHeight: true,
  maxHeightFraction: 1,
  builder: (context) {
    final route = ModalRoute.of(context)!;
    final router = GoRouter.maybeOf(context);
    final panel = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(nowPlayingPanelProvider.notifier);
    void close() {
      if (route.isCurrent) route.navigator?.pop();
    }

    Future<bool> leave() {
      close();
      return beforeNavigate!();
    }

    return QueuePanel(
      host: QueueHost.sheet,
      onClose: close,
      onEmptied: close,
      beforeNavigate: beforeNavigate != null
          ? leave
          : () {
              close();
              panel.close();
              // A shell destination must be pushed from the shell, below chat.
              if (router != null && router.canPop()) {
                router.pop();
              }
            },
    );
  },
);
