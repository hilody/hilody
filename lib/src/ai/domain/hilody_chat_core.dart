import 'dart:convert';

import 'chat_core.dart';
import 'conversation/ai_conversation.dart';
import 'conversation/ai_message.dart';
import 'conversation/parts.dart';
import 'conversation/parts_codec.dart';
import 'input/chat_input_builder.dart';
import 'input/system_prompt.dart';
import 'input/tool_selection.dart';
import 'loop/loop_context.dart';
import 'loop/loop_driver.dart';
import 'loop/loop_ports.dart';
import 'send_result.dart';
import 'skills/ai_skill.dart';
import 'tools/ai_tool_registry.dart';
import 'tools/read_tools.dart';
import 'tools/source_tools.dart';
import 'tools/tool_env.dart';
import 'tools/web_search_port.dart';
import 'tools/write_tools.dart';
import 'variables/chip_ref.dart';
import 'variables/chip_resolver.dart';
import 'variables/chip_scope.dart';
import 'variables/variable_catalog.dart';
import 'variables/variable_filler.dart';

/// The chat engine of this app.
class HilodyChatCore extends ChatCore {
  const HilodyChatCore();

  @override
  Iterable<AiToolProvider> get toolProviders => [
    readToolProvider,
    sourceToolProvider,
    writeToolProvider,
  ];

  @override
  ChatDriver driver({
    required int conversationId,
    required LoopStore store,
    required ModelRoundRunner runner,
    required LoopEnvironment env,
    bool recoveryPending = false,
    void Function()? onRecovered,
    void Function(Object error, StackTrace stack)? onInternalError,
  }) => LoopDriver(
    conversationId: conversationId,
    store: store,
    runner: runner,
    env: env,
    recoveryPending: recoveryPending,
    onRecovered: onRecovered,
    onInternalError: onInternalError,
  );

  @override
  Future<PreparedMessage> prepare(PrepareRequest request) async {
    final env = request.env;
    final skill = request.skill;
    final conversation = request.conversation;
    final settings = await env.settings();
    final prepared = await prepareMessage(
      text: request.text,
      chips: request.chips,
      env: env.toolEnv,
      scopes: request.scopes,
      groupEnabled: settings.groupEnabled,
      varBypass: request.varBypass,
      shortVersion: request.shortVersion,
      skill: skill,
    );
    if (prepared.failure != null) return prepared;
    // Only a tool that waits to be asked for is recorded.
    final asked = [
      for (final name in request.askedTools)
        if (env.registry.byName(name)?.onlyWhenAsked ?? false) name,
    ];
    final message = asked.isEmpty
        ? prepared
        : PreparedMessage.ok([
            ...prepared.parts,
            AskedToolsPart(asked),
          ], prepared.displayText);
    if (skill == null) return message;
    final plugin = await env.plugin(conversation);
    if (plugin != null &&
        await skillTooLarge(
          store: request.store,
          maxPartsBytes: request.maxPartsBytes,
          conversation: conversation,
          plugin: plugin,
          settings: settings,
          registry: env.registry,
          parts: message.parts,
        )) {
      return PreparedMessage.failed(
        SendSkillTooLarge(
          SkillOwner(
            conversationId: conversation.id,
            skillId: skill.id,
            name: skill.name,
          ),
        ),
      );
    }
    return message;
  }
}

/// Sees the request [skillTooLarge] builds, so that a test can hold it to the
/// one the round sends. Tests only.
void Function(ChatInputResult built)? debugOnSkillSizeCheck;

/// Whether the skill block of [parts] is what keeps them from being sent: the
/// round's own [buildChatInput] refuses the request with it and takes it
/// without, or the parts are over what the store keeps.
Future<bool> skillTooLarge({
  required LoopStore store,
  required int maxPartsBytes,
  required AiConversation conversation,
  required LoopPlugin plugin,
  required LoopSettings settings,
  required AiToolRegistry registry,
  required List<AiPart> parts,
}) async {
  if (utf8.encode(encodeParts(parts)).length > maxPartsBytes) return true;
  final history = await store.history(conversation.id);
  final tools = offeredTools(
    registry,
    permission: conversation.permission,
    groupEnabled: settings.groupEnabled,
    modelSupportsTools: plugin.capabilities.tools,
    allowed: skillToolScope(parts)?.toSet(),
    asked: askedTools(parts),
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
      webSearch: tools.any((t) => t.name == webSearchToolName),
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
