import 'conversation/parts.dart';
import 'output/chat_readiness.dart';
import 'settings/tool_groups.dart';
import 'variables/fill_issue.dart';
import 'variables/variable_catalog.dart';

/// Why a message could not be built from the composer.
sealed class SendIssue {
  const SendIssue();
}

/// A `{{variable}}` the app could not fill (missing data, group off, a
/// leftover `{{input}}`).
final class VariableIssue extends SendIssue {
  const VariableIssue(this.issue, {this.skillName});

  final FillIssue issue;

  /// The skill whose instructions hold the variable; null for the field.
  final String? skillName;
}

/// An attached chip whose data is not available now.
final class ChipUnavailable extends SendIssue {
  const ChipUnavailable(this.chip, this.reason, {this.notForAi = false});

  final ChipPart chip;
  final String reason;

  /// Refused because the source keeps its songs from the AI.
  final bool notForAi;
}

/// An attached chip whose privacy group is off.
final class ChipGroupOff extends SendIssue {
  const ChipGroupOff(this.chip, this.group);

  final ChipPart chip;
  final AiToolGroup group;
}

/// The one skill a refused send blames, in the conversation it was sent in.
class SkillOwner {
  const SkillOwner({
    required this.conversationId,
    required this.skillId,
    required this.name,
  });

  final int conversationId;
  final String skillId;
  final String name;
}

/// What `send` did.
sealed class SendResult {
  const SendResult();
}

/// The message was stored and the turn runs; [done] completes when the turn
/// parks or ends.
final class SendSent extends SendResult {
  const SendSent(this.done, {this.userMessageId});

  final Future<void> done;
  final int? userMessageId;
}

/// Data a variable or chip needs is missing or switched off; nothing was
/// sent and the attachments stay.
final class SendMissingData extends SendResult {
  const SendMissingData(this.issues, {this.skill});

  final List<SendIssue> issues;

  /// Set when the first of [issues], the one shown, is the skill's.
  final SkillOwner? skill;
}

/// A value is over the size limit. Call `send` again with
/// `shortVersion: true` to send the short version of [variables] (the
/// "send the short version" offer); nothing was sent.
final class SendOversize extends SendResult {
  const SendOversize(this.variables, {this.skillName, this.skill});

  final List<AiVariable> variables;

  /// The skill, when one of [variables] is in its instructions.
  final String? skillName;
  final SkillOwner? skill;
}

/// The skill's block makes the request, or the stored message, too large.
final class SendSkillTooLarge extends SendResult {
  const SendSkillTooLarge(this.skill);

  final SkillOwner skill;
}

/// The chat cannot send through its plugin now (no key, no model, removed).
final class SendBlocked extends SendResult {
  const SendBlocked(this.readiness);

  final ChatReadiness readiness;
}

/// A turn is already running; the message was dropped.
final class SendBusy extends SendResult {
  const SendBusy();
}

/// The message could not be stored.
final class SendFailed extends SendResult {
  const SendFailed();
}

/// The parts of a message ready to store, or why it cannot be built.
class PreparedMessage {
  const PreparedMessage.ok(this.parts, this.displayText) : failure = null;

  const PreparedMessage.failed(SendResult this.failure)
    : parts = const [],
      displayText = '';

  final List<AiPart> parts;

  /// The text with its variables shown as values (the title source).
  final String displayText;
  final SendResult? failure;
}
