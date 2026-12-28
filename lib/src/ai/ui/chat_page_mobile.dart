import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/chat_view/chat_view_state.dart';
import 'chat_header_title.dart';
import 'chat_host.dart';
import 'chat_menu.dart';
import 'chat_surface.dart';
import 'history_page.dart';

/// Pull either header down, or tap ⌄, to leave the phone chat, except while
/// renaming. The chat then waits in the round button. Back steps out of rename
/// mode, then the history, then leaves; with no answer running it closes the
/// chat for good.
class ChatPageMobile extends ConsumerWidget {
  const ChatPageMobile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final titleStyle = Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w700);
    final canPop = ref.watch(
      chatViewProvider.select((s) => !s.renaming && !s.historyOpen),
    );
    final historyOpen = ref.watch(
      chatViewProvider.select((s) => s.historyOpen),
    );
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(chatViewProvider.notifier).back();
      },
      child: Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          child: Column(
            children: [
              KPullArea(
                onStart: () => ref.read(chatViewProvider).renaming
                    ? KPullDrag.dead
                    : KPullPageRoute.startPullOf(context),
                child: historyOpen
                    ? ChatHistoryHeader(fullScreenPage: true, style: titleStyle)
                    : SizedBox(
                        height: KLayout.minTarget + KSpace.x2,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: KLayout.mobileHeaderEdge,
                          ),
                          child: Row(
                            children: [
                              KIconButton(
                                icon: KIcons.collapse,
                                tooltip: l10n.aiChatMinimise,
                                onPressed: ref.read(chatHostProvider).close,
                              ),
                              Expanded(
                                child: ChatHeaderTitle(style: titleStyle),
                              ),
                              const ChatMenu(menuWhileRenaming: false),
                            ],
                          ),
                        ),
                      ),
              ),
              const Expanded(child: ChatSurface()),
            ],
          ),
        ),
      ),
    );
  }
}
