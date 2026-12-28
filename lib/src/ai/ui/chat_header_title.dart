import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/chat_conversation_providers.dart';
import '../state/chat_session.dart';
import '../state/chat_view/chat_view_state.dart';
import 'chat_rename_field.dart';

/// The name of the open conversation, as shown in the header: the empty name
/// of a new conversation reads "Cuộc trò chuyện mới".
String chatTitleOf(WidgetRef ref, AppLocalizations l10n) {
  final title = chatStoredTitleOf(ref);
  return title.trim().isEmpty ? l10n.aiChatNewTitle : title;
}

/// The name as stored: empty while the conversation has none yet. Prefers an
/// in-flight rename title so closing the field never flashes the old name.
String chatStoredTitleOf(WidgetRef ref) {
  final id = ref.watch(chatSessionProvider.select((s) => s.conversationId));
  if (id == null) return '';
  final pending = ref.watch(
    pendingChatTitlesProvider.select((m) => m[id]?.title),
  );
  if (pending != null) return pending;
  return ref.watch(chatConversationProvider(id)).value?.title ?? '';
}

/// Title of the chat header. A tap turns it into an input (Enter saves, Esc
/// cancels; the ✓ button of the menu saves too). The rename state lives in
/// `chatViewProvider`, so the shell's Esc and the phone's Back can reach it.
class ChatHeaderTitle extends ConsumerWidget {
  const ChatHeaderTitle({super.key, required this.style});

  /// Text style of the title; the panel and the phone page differ.
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final renaming = ref.watch(chatViewProvider.select((s) => s.renaming));
    // Watched here: the tap below may not watch.
    final stored = chatStoredTitleOf(ref);
    final title = chatTitleOf(ref, l10n);
    if (renaming) {
      final view = ref.read(chatViewProvider.notifier);
      return ChatRenameField(
        initial: ref.read(chatViewProvider).renameText,
        style: style,
        onCancel: view.cancelRename,
        onChanged: view.setRenameText,
        onSubmitted: (text) {
          view.setRenameText(text);
          view.commitRename();
        },
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Tooltip(
        message: l10n.aiChatMenuRename,
        child: Semantics(
          button: true,
          child: KFocusInkWell(
            borderRadius: BorderRadius.circular(KSpace.x2),
            // A conversation without a name starts with an empty input (the
            // placeholder is only a hint), so saving untouched keeps auto-titling.
            onTap: () =>
                ref.read(chatViewProvider.notifier).startRename(stored),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.x2,
                vertical: KSpace.x1,
              ),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
                textScaler: pageTitleScaler(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
