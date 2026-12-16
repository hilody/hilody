import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/state/now_playing_panel.dart';
import '../queue_host.dart';
import '../queue_panel.dart';

/// Keep the conversation on its route while browsing the queue.
Future<void> showChatQueueSheet(BuildContext context) => showKSheet<void>(
  context,
  fixedHeight: true,
  maxHeightFraction: 1,
  alwaysBottom: true,
  builder: (context) {
    final route = ModalRoute.of(context)!;
    final router = GoRouter.maybeOf(context);
    final panel = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(nowPlayingPanelProvider.notifier);
    void close() {
      if (route.isCurrent) {
        route.navigator?.pop();
      }
    }

    return QueuePanel(
      host: QueueHost.sheet,
      onClose: close,
      onEmptied: close,
      beforeNavigate: () {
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
