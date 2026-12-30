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
import '../domain/send_result.dart';
import '../domain/skills/ai_skill.dart';
import '../domain/tools/ai_tool_registry.dart';
import '../domain/tools/tool_env.dart';
import '../domain/variables/chip_ref.dart';
import '../domain/variables/chip_resolver.dart';
import '../domain/variables/chip_scope.dart';
import '../domain/variables/variable_catalog.dart';
import '../domain/variables/variable_filler.dart';

export '../domain/send_result.dart';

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
