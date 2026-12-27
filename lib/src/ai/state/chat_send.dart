import 'package:flutter/foundation.dart' show visibleForTesting;

import '../data/conversation_store.dart';
import '../data/loop_store_adapter.dart';
import '../domain/conversation/ai_conversation.dart';
import '../domain/conversation/ai_message.dart';
import '../domain/conversation/parts.dart';
import '../domain/conversation/parts_codec.dart';
import '../domain/input/chat_input_builder.dart';
import '../domain/input/system_prompt.dart';
import '../domain/input/tool_selection.dart';
import '../domain/loop/loop_context.dart';
import '../domain/loop/loop_ports.dart';
import '../domain/output/chat_readiness.dart';
import '../domain/settings/tool_groups.dart';
import '../domain/skills/ai_skill.dart';
import '../domain/tools/ai_tool_registry.dart';
import '../domain/tools/tool_env.dart';
import '../domain/variables/chip_ref.dart';
import '../domain/variables/chip_resolver.dart';
import '../domain/variables/variable_catalog.dart';
import '../domain/variables/variable_filler.dart';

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

/// Says which skill a refusal of [failure] is about, so that the note left by
/// it can go when the skill does.
SendResult withSkillOwner(SendResult failure, SkillOwner? owner) {
  if (owner == null) return failure;
  switch (failure) {
    case SendMissingData(:final issues)
        when issues.first is VariableIssue &&
            (issues.first as VariableIssue).skillName != null:
      return SendMissingData(issues, skill: owner);
    case SendOversize(:final variables, :final skillName?):
      return SendOversize(variables, skillName: skillName, skill: owner);
    default:
      return failure;
  }
}

/// Sees the request [skillTooLarge] builds, so that a test can hold it to the
/// one the round sends.
@visibleForTesting
void Function(ChatInputResult built)? debugOnSkillSizeCheck;

/// Whether the skill block of [parts] is what keeps them from being sent: the
/// round's own [buildChatInput] refuses the request with it and takes it
/// without, or the parts are over what the store keeps.
Future<bool> skillTooLarge({
  required ConversationStore store,
  required AiConversation conversation,
  required LoopPlugin plugin,
  required LoopSettings settings,
  required AiToolRegistry registry,
  required List<AiPart> parts,
}) async {
  if (utf8Size(encodeParts(parts)) > store.limits.partsJsonBytes) return true;
  final history = await LoopStoreAdapter(store).history(conversation.id);
  final tools = offeredTools(
    registry,
    permission: conversation.permission,
    groupEnabled: settings.groupEnabled,
    modelSupportsTools: plugin.capabilities.tools,
    allowed: skillToolScope(parts)?.toSet(),
  );
  final boundary = newChatBoundary();
  ChatInputResult build(List<AiPart> userParts) => buildChatInput(
    binding: bindingOf(plugin),
    history: [
      ...history,
      HistoryRow(
        AiMessage(
          id: 0,
          conversationId: conversation.id,
          seq: (history.isEmpty ? 0 : history.last.message.seq) + 1,
          role: AiMessageRole.user,
          parts: userParts,
          state: AiMessageState.complete,
          createdAt: DateTime.now(),
        ),
      ),
    ],
    tools: tools,
    capabilities: plugin.capabilities,
    system: buildChatSystemPrompt(
      permission: conversation.permission,
      boundary: boundary,
      instructions: settings.instructions,
    ),
    boundary: boundary,
    maxOutputTokens: plugin.maxOutputTokens,
  );
  final full = build(parts);
  debugOnSkillSizeCheck?.call(full);
  return full is ChatInputTooLarge &&
      build([...parts.where((p) => p is! SkillPart)]) is ChatInputBuilt;
}

/// Resolves the chips and fills the variables of [text] and of [skill]. The
/// skill comes first, then the chips (each followed by its fenced data), then
/// the user's text with its variable data interleaved. The skill's variables
/// never pass a switched-off group, whatever [varBypass] says.
Future<PreparedMessage> prepareMessage({
  required String text,
  required List<ChipPart> chips,
  required ToolEnv env,
  required ChipScopePort scopes,
  required ToolGroupSwitches groupEnabled,
  required bool varBypass,
  required bool shortVersion,
  AiSkill? skill,
}) async {
  final resolver = ChipResolver(
    env: env,
    scopes: scopes,
    groupEnabled: groupEnabled,
    varBypass: varBypass,
  );
  final issues = <SendIssue>[];
  final chipParts = <AiPart>[];
  for (final chip in chips) {
    final resolution = await resolver.resolve(
      ChipRef(
        kind: chip.kind,
        ref: chip.ref,
        label: chip.label,
        tracks: chip.tracks,
      ),
    );
    switch (resolution) {
      case ChipResolved(chip: final resolved, :final data):
        chipParts
          ..add(resolved)
          ..add(data);
      case ChipBlocked(:final group):
        issues.add(ChipGroupOff(chip, group));
      case ChipMissing(:final reason, :final notForAi):
        issues.add(ChipUnavailable(chip, reason, notForAi: notForAi));
    }
  }
  final fill = await fillVariables(
    text: text,
    env: env,
    groupEnabled: groupEnabled,
    varBypass: varBypass,
    shortVersion: shortVersion,
  );
  final skillFill = skill == null
      ? null
      : await fillVariables(
          text: skill.instructions,
          env: env,
          groupEnabled: groupEnabled,
          varBypass: false,
          shortVersion: shortVersion,
        );
  final oversize = <AiVariable>{};
  String? oversizeSkill;
  for (final (result, skillName) in [(skillFill, skill?.name), (fill, null)]) {
    switch (result) {
      case FillBlocked(issues: final blocked):
        issues.addAll([
          for (final i in blocked) VariableIssue(i, skillName: skillName),
        ]);
      case FillOversize(:final variables):
        oversize.addAll(variables);
        oversizeSkill ??= skillName;
      case FillDone() || null:
        break;
    }
  }
  if (issues.isNotEmpty) {
    return PreparedMessage.failed(SendMissingData(issues));
  }
  if (oversize.isNotEmpty) {
    return PreparedMessage.failed(
      SendOversize([...oversize], skillName: oversizeSkill),
    );
  }
  final done = fill as FillDone;
  return PreparedMessage.ok([
    if (skill != null)
      SkillPart(
        source: skill.source,
        id: skill.id,
        name: skill.name,
        tools: skill.tools,
        content: (skillFill! as FillDone).parts,
      ),
    ...chipParts,
    ...done.parts,
  ], done.displayText);
}
