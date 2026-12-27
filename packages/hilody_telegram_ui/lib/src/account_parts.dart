/// What the account page of the app shows for a bot. The counts, the rows and
/// the dialogs shared with other sources stay the app's.
library;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'strings.dart';

/// The bot no longer knows whose chat is its owner's (two folders of private
/// chats after signing in again): songs sent to it stop showing until linked.
class BotRelinkNotice extends StatelessWidget {
  const BotRelinkNotice({
    super.key,
    required this.folderName,
    required this.onRelink,
  });

  final String folderName;

  /// Opens [BotChatPage].
  final VoidCallback onRelink;

  @override
  Widget build(BuildContext context) {
    final s = BotStrings.of(context);
    return KInlineNotice(
      icon: KIcons.bot,
      title: s.relinkTitle,
      message: s.relinkBody(folderName),
      actionLabel: s.relink,
      onAction: onRelink,
    );
  }
}

/// Asks before a channel, or with [ownerChat] the songs sent to the bot, leaves
/// the Library. A bot has no list of its own, so it also leaves the bot's.
Future<bool> confirmRemoveBotFolder(
  BuildContext context,
  String name, {
  required bool ownerChat,
}) {
  final s = BotStrings.of(context);
  return confirmAction(
    context,
    title: s.removeTitle(name),
    message: s.removeBody,
    details: Text(ownerChat ? s.removeChatNote : s.removeChannelNote),
    confirmLabel: s.remove,
    cancelLabel: s.cancel,
    destructive: true,
  );
}
