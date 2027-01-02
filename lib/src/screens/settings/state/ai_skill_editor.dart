import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../ai/domain/settings/tool_groups.dart';
import '../../../ai/domain/skills/ai_skill.dart';
import '../../../ai/domain/skills/skill_validation.dart';
import '../../../ai/domain/tools/ai_tool_registry.dart';
import '../../../ai/state/ai_settings_providers.dart';
import '../../../ai/state/ai_skill_providers.dart';
import '../../../ai/state/chat_providers.dart';
import '../../../ai/state/skill_ops.dart';

final _log = Logger('settings.ai_skill_editor');

/// What the editor opens on: a new skill, the skill [id], or a new skill
/// filled from another one.
///
/// Compared by identity: one opened page = one target = one editor, so a page
/// opened again while the old one still slides out starts afresh. The page
/// keeps its target in its State.
class SkillEditorTarget {
  SkillEditorTarget.create() : id = null, copySuffix = null, shown = null;

  SkillEditorTarget.edit(String this.id) : copySuffix = null, shown = null;

  /// [shown] is what another editor has on screen; without it the stored
  /// texts of [id] are copied. [copySuffix] is " (copy)" in the user's
  /// language.
  SkillEditorTarget.copyOf(
    String this.id, {
    required String this.copySuffix,
    this.shown,
  });

  final String? id;
  final String? copySuffix;
  final SkillDraft? shown;

  bool get isCopy => copySuffix != null;
  bool get isEdit => id != null && !isCopy;
}

/// What the user has typed and chosen so far.
@immutable
class SkillEditorState {
  const SkillEditorState({
    required this.target,
    required this.initial,
    required this.name,
    required this.description,
    required this.instructions,
    required this.allTools,
    required this.chosenTools,
    this.updatedAt = 0,
    this.done = false,
    this.unsaved = false,
  });

  factory SkillEditorState.from(
    SkillEditorTarget target,
    SkillDraft draft, {
    int updatedAt = 0,
    bool unsaved = false,
  }) => SkillEditorState(
    target: target,
    initial: draft,
    name: draft.name,
    description: draft.description,
    instructions: draft.instructions,
    allTools: draft.tools == null,
    chosenTools: draft.tools ?? const [],
    updatedAt: updatedAt,
    unsaved: unsaved,
  );

  final SkillEditorTarget target;

  /// What the editor opened with.
  final SkillDraft initial;

  final String name;
  final String description;
  final String instructions;

  /// "Every enabled tool". [chosenTools] is kept while it is on, so switching
  /// back loses nothing.
  final bool allTools;
  final List<String> chosenTools;

  /// That of the edited skill, as read.
  final int updatedAt;

  /// Saved or deleted: nothing is left to lose or to write.
  final bool done;

  /// A copy of unsaved text on another screen: unsaved work from the start,
  /// until the user discards it.
  final bool unsaved;

  /// The tools to store: null = every enabled tool.
  List<String>? get tools => allTools ? null : chosenTools;

  SkillDraft get draft => (
    name: name,
    description: description,
    instructions: instructions,
    tools: tools,
  );

  bool get dirty =>
      !done &&
      (unsaved ||
          name != initial.name ||
          description != initial.description ||
          instructions != initial.instructions ||
          !listEquals(tools, initial.tools));

  bool canSave(List<SkillIssue> issues) => !done && issues.isEmpty;

  SkillEditorState copyWith({
    String? name,
    String? description,
    String? instructions,
    bool? allTools,
    List<String>? chosenTools,
    bool? done,
  }) => SkillEditorState(
    target: target,
    initial: initial,
    name: name ?? this.name,
    description: description ?? this.description,
    instructions: instructions ?? this.instructions,
    allTools: allTools ?? this.allTools,
    chosenTools: chosenTools ?? this.chosenTools,
    updatedAt: updatedAt,
    done: done ?? this.done,
    unsaved: unsaved,
  );
}

/// Editor of one skill. Changes only touch this state; [save] and [delete] go
/// through [SkillOps]. The state is null when the skill to edit or copy is
/// gone.
class SkillEditor extends AsyncNotifier<SkillEditorState?> {
  SkillEditor(this.target);

  final SkillEditorTarget target;

  bool _writing = false;

  @override
  Future<SkillEditorState?> build() async {
    // Read, not watched: a change elsewhere must not reset what is typed.
    final skills = await ref.read(aiSkillsProvider.future);
    final id = target.id;
    final source = skills.where((s) => s.id == id).firstOrNull;
    if (id != null && source == null && target.shown == null) return null;
    var draft =
        target.shown ??
        (
          name: source?.name ?? '',
          description: source?.description ?? '',
          instructions: source?.instructions ?? '',
          tools: source?.tools,
        );
    final suffix = target.copySuffix;
    if (suffix != null) {
      draft = (
        name: _copyName(cleanSkillLine(draft.name), suffix, skills),
        description: draft.description,
        instructions: draft.instructions,
        tools: draft.tools,
      );
    }
    return SkillEditorState.from(
      target,
      draft,
      updatedAt: source?.updatedAt ?? 0,
      unsaved: target.shown != null,
    );
  }

  /// The name the store would give a copy.
  static String _copyName(String base, String suffix, List<AiSkill> skills) {
    final taken = {for (final s in skills) s.name.toLowerCase()};
    var name = clipSkillName(base, suffix);
    for (var n = 2; taken.contains(name.toLowerCase()); n++) {
      name = clipSkillName(base, '$suffix ($n)');
    }
    return name;
  }

  /// Back to what the editor opened with, which is clean from now on.
  void reset() => _change(
    (s) => SkillEditorState.from(target, s.initial, updatedAt: s.updatedAt),
  );

  void setName(String value) =>
      _changeText(value, (s) => s.name, (s) => s.copyWith(name: value));

  void setDescription(String value) => _changeText(
    value,
    (s) => s.description,
    (s) => s.copyWith(description: value),
  );

  void setInstructions(String value) => _changeText(
    value,
    (s) => s.instructions,
    (s) => s.copyWith(instructions: value),
  );

  void setAllTools(bool value) => _change((s) => s.copyWith(allTools: value));

  /// Ticks every tool of [group], or unticks them all when all are chosen.
  /// Other names stay where they are.
  void toggleGroup(AiToolGroup group) => _change((s) {
    final names = [
      for (final t in ref.read(aiToolRegistryProvider).all)
        if (t.group == group && !t.onlyWhenAsked) t.name,
    ];
    final chosen = s.chosenTools;
    return s.copyWith(
      chosenTools: names.every(chosen.contains)
          ? [
              for (final n in chosen)
                if (!names.contains(n)) n,
            ]
          : [
              ...chosen,
              for (final n in names)
                if (!chosen.contains(n)) n,
            ],
    );
  });

  /// Drops a stored name from the list.
  void removeTool(String name) => _change(
    (s) => s.copyWith(
      chosenTools: [
        for (final n in s.chosenTools)
          if (n != name) n,
      ],
    ),
  );

  void _change(SkillEditorState Function(SkillEditorState) change) {
    final s = state.value;
    if (s != null) state = AsyncData(change(s));
  }

  /// For the text fields: they also report a mere caret move.
  void _changeText(
    String value,
    String Function(SkillEditorState) current,
    SkillEditorState Function(SkillEditorState) change,
  ) {
    final s = state.value;
    if (s != null && current(s) != value) _change(change);
  }

  /// Writes the skill. Null when nothing was tried (a write is running or
  /// done) or the write threw. Any result but [SkillWritten] leaves the typed
  /// text as it is.
  Future<SkillWrite?> save() => _write((s, ops) {
    return target.isEdit
        ? ops.edit(target.id!, s.draft, expectedUpdatedAt: s.updatedAt)
        : ops.create(s.draft);
  });

  /// Removes the edited skill; null as for [save], and for a new one.
  Future<SkillWrite?> delete() async => target.isEdit
      ? _write(
          (s, ops) => ops.delete(target.id!, expectedUpdatedAt: s.updatedAt),
        )
      : null;

  Future<SkillWrite?> _write(
    Future<SkillWrite> Function(SkillEditorState, SkillOps) write,
  ) async {
    final s = state.value;
    if (s == null || s.done || _writing) return null;
    _writing = true;
    try {
      final result = await write(s, ref.read(skillOpsProvider));
      if (result is SkillWritten && ref.mounted) {
        _change((now) => now.copyWith(done: true));
      }
      return result;
    } on Object catch (e, st) {
      // Without the error text: it can carry what the user wrote.
      _log.warning('writing a skill failed: ${e.runtimeType}', null, st);
      return null;
    } finally {
      _writing = false;
    }
  }
}

final skillEditorProvider =
    AsyncNotifierProvider.family<
      SkillEditor,
      SkillEditorState?,
      SkillEditorTarget
    >(SkillEditor.new, isAutoDispose: true, retry: (_, _) => null);

/// What keeps the typed skill from being saved. Empty until it is loaded, and
/// once it is saved: its own name is in the list then.
final skillEditorIssuesProvider = Provider.autoDispose
    .family<List<SkillIssue>, SkillEditorTarget>((ref, target) {
      final s = ref.watch(skillEditorProvider(target)).value;
      if (s == null || s.done) return const [];
      return validateSkill(
        name: s.name,
        description: s.description,
        instructions: s.instructions,
        tools: s.tools,
        existingNames: [
          for (final other in ref.watch(aiSkillsProvider).value ?? <AiSkill>[])
            if (!target.isEdit || other.id != target.id) other.name,
        ],
      );
    });

/// How much of a group's tools the skill has chosen.
enum SkillToolChoice { none, part, all }

/// The row of one tool group. [enabled] is its switch in Settings.
typedef SkillToolRow = ({
  AiToolGroup group,
  SkillToolChoice choice,
  int chosen,
  int total,
  bool enabled,
});

/// Each group that has tools, in the order of the tools page, with how many of
/// [names] it holds, and the [names] no tool has. A tool that is offered only
/// when asked for is in no group, as ticking it would change nothing; a skill
/// that has its name lists it with the unknown ones, to remove it.
({
  List<({AiToolGroup group, int chosen, int total})> groups,
  List<String> unknown,
})
groupSkillTools(AiToolRegistry registry, Set<String> names) {
  final groups = <({AiToolGroup group, int chosen, int total})>[];
  for (final group in AiToolGroup.values) {
    final tools = registry.all.where(
      (t) => t.group == group && !t.onlyWhenAsked,
    );
    if (tools.isEmpty) continue;
    groups.add((
      group: group,
      chosen: tools.where((t) => names.contains(t.name)).length,
      total: tools.length,
    ));
  }
  return (
    groups: groups,
    unknown: [
      for (final name in names)
        if (registry.byName(name)?.onlyWhenAsked ?? true) name,
    ],
  );
}

/// One row per group that has tools, in the order of the tools page, and the
/// chosen names no tool has.
final skillEditorToolsProvider = Provider.autoDispose
    .family<
      ({List<SkillToolRow> rows, List<String> unknown}),
      SkillEditorTarget
    >((ref, target) {
      final chosen = ref.watch(
        skillEditorProvider(target).select((s) => s.value?.chosenTools),
      );
      final names = {...?chosen};
      final (:groups, :unknown) = groupSkillTools(
        ref.watch(aiToolRegistryProvider),
        names,
      );
      return (
        rows: [
          for (final (:group, :chosen, :total) in groups)
            (
              group: group,
              choice: chosen == 0
                  ? SkillToolChoice.none
                  : chosen == total
                  ? SkillToolChoice.all
                  : SkillToolChoice.part,
              chosen: chosen,
              total: total,
              enabled: ref.watch(aiToolGroupProvider(group)),
            ),
        ],
        unknown: unknown,
      );
    });
