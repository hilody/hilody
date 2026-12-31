import '../../domain/conversation/parts.dart';
import '../chat_session.dart';
import 'composer_view.dart';

/// Sends [text], with the chips it names in [mentions], through [session] and
/// records what a refusal leaves for the composer to show: nothing was sent and
/// the text stays where it was.
///
/// A blocked send (readiness) and a busy one need no note of their own: the
/// readiness notice is already on screen, and a busy turn keeps the text.
Future<SendResult> sendFromComposer({
  required ChatSessionController session,
  required ComposerSendNotice notice,
  required String text,
  Map<String, ChipPart>? mentions,
  bool shortVersion = false,
}) async {
  final sentTo = notice.target;
  final result = await session.send(
    text,
    shortVersion: shortVersion,
    mentions: mentions,
  );
  recordSendResult(notice, result, sentTo: sentTo);
  return result;
}

/// Records what [result] leaves for the composer to show. Split from
/// [sendFromComposer] so a caller that writes the field after a refusal can
/// record the note afterwards (editing the field ends the note). [sentTo] is
/// the notice's `target` when the send started.
void recordSendResult(
  ComposerSendNotice notice,
  SendResult result, {
  (String?, String?)? sentTo,
}) {
  switch (result) {
    case SendSent():
      notice.clear();
    case SendMissingData(:final issues, :final skill):
      notice.set(NoticeMissingData(issues, skill: skill));
    case SendOversize(:final variables, :final skill):
      notice.set(NoticeOversize(variables, skill: skill), sentTo: sentTo);
    case SendSkillTooLarge(:final skill):
      notice.set(NoticeSkillTooLarge(skill), sentTo: sentTo);
    case SendFailed():
      notice.set(const NoticeSendFailed());
    case SendBlocked() || SendBusy():
      break;
  }
}
