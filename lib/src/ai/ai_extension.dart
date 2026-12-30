import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../extension/hilody_extension.dart';
import '../extension/state/extension_registry.dart';
import 'state/chat_core_provider.dart';
import 'state/chat_flush.dart';
import 'ui/chat_host.dart';
import 'ui/chat_page_mobile.dart';

/// The AI module's entries in the app's extension points: the flush hook that
/// writes the text streamed so far when the app pauses or exits, and the
/// phone's chat page (`/chat`, on the root navigator, above the shell).
class AiExtension implements HilodyExtension {
  const AiExtension();

  @override
  String get id => 'ai';

  @override
  void register(ExtensionRegistry registry) {
    registry
      ..addFlushHook(flushChat)
      ..addLiveFlushHook(flushChat)
      ..addRoute(
        GoRoute(
          path: chatPath,
          // No chat page without a chat engine.
          redirect: (context, _) =>
              ProviderScope.containerOf(
                    context,
                    listen: false,
                  ).read(chatCoreProvider) ==
                  null
              ? '/'
              : null,
          pageBuilder: (context, state) {
            final app = ProviderScope.containerOf(context, listen: false);
            return KPullPage<void>(
              key: state.pageKey,
              growsFrom: _growsFrom(app, state.extra),
              shrinksTo: () => _shrinksTo(app),
              child: const ChatPageMobile(),
            );
          },
        ),
      );
  }

  /// The place to grow out of comes as four numbers: left, top, width, height.
  /// Without them the page slides up.
  KPullPlace? _growsFrom(ProviderContainer app, Object? extra) {
    if (extra case [
      final double left,
      final double top,
      final double width,
      final double height,
    ]) {
      return (
        place: Rect.fromLTWH(left, top, width, height),
        icon: app.read(chatHostProvider).buttonIcon,
      );
    }
    return null;
  }

  KPullPlace? _shrinksTo(ProviderContainer app) {
    final host = app.read(chatHostProvider);
    final place = host.placeToShrinkInto();
    return place == null ? null : (place: place, icon: host.buttonIcon);
  }
}
