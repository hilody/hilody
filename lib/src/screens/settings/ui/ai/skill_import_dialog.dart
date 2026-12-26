import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/skills/ai_skill.dart';
import '../../../../ai/domain/skills/skill_md_codec.dart';
import '../../../../ai/domain/skills/skill_validation.dart';
import '../../../../ai/state/skill_ops.dart';
import '../../../../ai/ui/ai_builtin_texts.dart';
import '../../../../ai/domain/variables/template_analysis.dart';
import '../../../../ai/domain/variables/variable_catalog.dart';
import '../../../../ai/state/ai_settings_providers.dart';
import '../../../../ai/state/chat_providers.dart';
import 'ai_tools_section.dart' show aiToolGroupTexts;

/// "Nhập skill “…”?": everything [draft] would store. True only for Nhập.
Future<bool> confirmSkillImport(
  BuildContext context, {
  required String file,
  required SkillMdResult parsed,
  required SkillDraft draft,
  required int ignored,
}) async {
  // Where the dialog body scrolls, for its keys.
  final body = GlobalKey();
  // reuse-ok: confirm-dialog: confirmAction is narrower and pops on every tap
  final agreed = await showKDialog<bool>(
    context,
    maxWidth: KLayout.dialogWide,
    builder: (context) {
      final l10n = AppLocalizations.of(context);
      return Focus(
        // Focused from the start, so the keys scroll before any Tab.
        autofocus: true,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: (_, event) {
          final content = body.currentContext;
          return _scrollKey(
            event,
            content == null ? null : Scrollable.maybeOf(content)?.position,
          );
        },
        // reuse-ok: raw-alert-dialog: the box handles the scroll keys itself
        child: AlertDialog(
          scrollable: true,
          title: Text(l10n.aiSetSkillImpTitle(draft.name)),
          // Tab goes through the boxes first, also those out of sight.
          content: FocusTraversalGroup(
            child: _ImportDetails(
              key: body,
              file: file,
              parsed: parsed,
              draft: draft,
              ignored: ignored,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              // Once: the dialog is leaving after the first tap.
              onPressed: () {
                if (ModalRoute.of(context)?.isCurrent ?? false) {
                  Navigator.of(context).pop(true);
                }
              },
              child: Text(l10n.aiSetSkillImpConfirm),
            ),
          ],
        ),
      );
    },
  );
  return agreed ?? false;
}

/// Scrolls [position] with the arrow and page keys; ignored at its end, so an
/// outer scroll or the focus takes the key.
KeyEventResult _scrollKey(KeyEvent event, ScrollPosition? position) {
  // Shift with these keys selects text.
  if (event is KeyUpEvent ||
      position == null ||
      HardwareKeyboard.instance.isShiftPressed) {
    return KeyEventResult.ignored;
  }
  final page = position.viewportDimension * 0.8;
  final by = switch (event.logicalKey) {
    LogicalKeyboardKey.arrowUp => -40.0,
    LogicalKeyboardKey.arrowDown => 40.0,
    LogicalKeyboardKey.pageUp => -page,
    LogicalKeyboardKey.pageDown => page,
    _ => 0.0,
  };
  final to = (position.pixels + by).clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  if (to == position.pixels) return KeyEventResult.ignored;
  position.jumpTo(to);
  return KeyEventResult.handled;
}

/// A text from the file in a box of at most 200 that scrolls on its own, by
/// drag, wheel or keys, with a bar while there is more.
class _ScrollBox extends StatefulWidget {
  const _ScrollBox({required this.child, this.label, this.color});

  /// Read by screen readers for the box.
  final String? label;
  final Widget child;

  /// The fill, with room for the text inside it; none without.
  final Color? color;

  @override
  State<_ScrollBox> createState() => _ScrollBoxState();
}

class _ScrollBoxState extends State<_ScrollBox> {
  final _controller = ScrollController();
  bool _focused = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: widget.label,
    child: Focus(
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: (_, event) => _scrollKey(
        event,
        _controller.hasClients ? _controller.position : null,
      ),
      child: KFocusRing(
        focused: _focused,
        radius: KRadius.md,
        // Text without a fill reaches the edge: the ring stays off it.
        inset: widget.color == null ? KSpace.x1 : 0,
        child: Container(
          constraints: const BoxConstraints(maxHeight: 200),
          clipBehavior: widget.color == null ? Clip.none : Clip.antiAlias,
          decoration: BoxDecoration(
            color: widget.color,
            borderRadius: KRadius.md,
          ),
          child: Scrollbar(
            controller: _controller,
            thumbVisibility: true,
            thickness: 4,
            child: ScrollConfiguration(
              // The desktop would add a second bar.
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _controller,
                // The right side is the scroll bar's.
                padding: widget.color == null
                    ? const EdgeInsets.only(right: KSpace.x3)
                    : const EdgeInsets.all(KSpace.x3),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ImportDetails extends ConsumerWidget {
  const _ImportDetails({
    super.key,
    required this.file,
    required this.parsed,
    required this.draft,
    required this.ignored,
  });

  final String file;
  final SkillMdResult parsed;
  final SkillDraft draft;

  /// Files of a zip that were not read.
  final int ignored;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    // [named]: the child says [label] to screen readers itself.
    Widget block(String label, Widget child, {bool named = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          excluding: named,
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        child,
      ],
    );

    // The name is the parsed one, or that with " (n)".
    final renamed = draft.name != parsed.name;
    final cut = parsed.description.runes.length > skillDescriptionMaxChars;

    final variables = <String, Widget>{};
    for (final span in analyzeTemplate(draft.instructions, (_) => true).spans) {
      final variable = span.variable;
      // Keyed by the whole name: two long ones may be cut to the same text.
      final key = variable == null
          ? '{{${span.name}}}'
          : variableToken(variable);
      final token = variable == null
          ? '{{${shortVariableName(span.name)}}}'
          : key;
      final group = variable?.group;
      variables[key] = variable == null || variable == AiVariable.input
          ? Text(
              '$token · ${variable == null ? l10n.aiSetSkillImpVarBad : l10n.aiSetSkillImpVarInput}',
              style: TextStyle(color: scheme.error),
            )
          : Text(
              [
                    token,
                    if (group != null) aiToolGroupTexts(l10n, group).title,
                  ].join(' · ') +
                  (group != null && !ref.watch(aiToolGroupProvider(group))
                      ? ' (${l10n.aiSetSkillImpVarOff})'
                      : ''),
            );
    }

    final tools = draft.tools;
    final registry = ref.watch(aiToolRegistryProvider);
    final chosen = <String>[];
    var unknown = const <String>[];
    if (tools != null) {
      final names = {...tools};
      final all = registry.all;
      final groups = {
        for (final t in all)
          if (names.contains(t.name)) t.group,
      };
      for (final group in groups) {
        final inGroup = all.where((t) => t.group == group);
        final count = inGroup.where((t) => names.contains(t.name)).length;
        chosen.add(
          [
            aiToolGroupTexts(l10n, group).title,
            if (count < inGroup.length)
              l10n.aiSetSkillToolPart(count, inGroup.length),
          ].join(' · '),
        );
      }
      unknown = [
        for (final name in names)
          if (registry.byName(name) == null) name,
      ];
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.x3,
      children: [
        block(l10n.aiSetSkillImpFile, Text(file)),
        block(
          l10n.aiSetSkillImpDesc,
          Text(
            draft.description.isEmpty
                ? l10n.aiSetSkillImpNoDesc
                : draft.description,
          ),
        ),
        if (cut) Text(l10n.aiSetSkillImpCut, style: note),
        block(
          l10n.aiSetSkillImpIns,
          _ScrollBox(
            label: l10n.aiSetSkillImpInsBox,
            color: scheme.surfaceContainerHighest,
            child: SelectableText(draft.instructions),
          ),
        ),
        block(
          l10n.aiSetSkillImpVars,
          variables.isEmpty
              ? Text(l10n.aiSetSkillImpNoVars)
              : _ScrollBox(
                  label: l10n.aiSetSkillImpVars,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [...variables.values],
                  ),
                ),
          named: variables.isNotEmpty,
        ),
        block(
          l10n.aiSetSkillImpTools,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (tools == null) Text(l10n.aiSetSkillImpAllTools),
              if (chosen.isNotEmpty) Text(chosen.join(', ')),
              // The count stays in sight while the names scroll.
              if (unknown.length > 5)
                ExcludeSemantics(
                  child: Text(l10n.aiSetSkillImpUnknownCount(unknown.length)),
                ),
              if (unknown.isNotEmpty)
                _ScrollBox(
                  label: unknown.length > 5
                      ? l10n.aiSetSkillImpUnknownCount(unknown.length)
                      : null,
                  child: Text(
                    l10n.aiSetSkillImpUnknownTools(unknown.join(', ')),
                  ),
                ),
              if (tools != null && chosen.isEmpty)
                Text(
                  l10n.aiSetSkillImpNoTool,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
        if (renamed)
          Text(
            l10n.aiSetSkillImpRenamed(
              parsed.name,
              RegExp(r'\(\d+\)$').stringMatch(draft.name) ?? '',
            ),
            style: note,
          ),
        if (parsed.removedInvisible)
          Text(l10n.aiSetSkillImpInvisible, style: note),
        if (ignored > 0) Text(l10n.aiSetSkillImpIgnored(ignored), style: note),
        Text(l10n.aiSetSkillImpNote),
      ],
    );
  }
}
