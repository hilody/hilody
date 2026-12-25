import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../ai/domain/settings/tool_groups.dart';
import '../../../ai/domain/skills/store_skill.dart';
import '../../../ai/state/ai_settings_providers.dart';
import '../../../ai/state/chat_providers.dart';
import '../../../ai/state/store_skill_providers.dart';
import '../../../ai/ui/ai_builtin_texts.dart';
import '../../plugins/common/plugin_labels.dart';
import '../../settings/state/ai_skill_editor.dart' show groupSkillTools;
import '../../settings/ui/ai/ai_tools_section.dart' show aiToolGroupTexts;

/// The blocks of a skill's page, top to bottom as the mockup has them.

/// Tile, name, "author · version · size", the repository when it is not
/// Hilody's, and the description. [size] is null until the file is read.
class SkillHero extends StatelessWidget {
  const SkillHero({
    super.key,
    required this.name,
    required this.author,
    required this.version,
    required this.size,
    required this.repository,
    required this.description,
  });

  final String name;
  final String author;
  final int version;
  final int? size;
  final String? repository;
  final String description;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: KSpace.x9,
              height: KSpace.x9,
              decoration: BoxDecoration(
                color: scheme.tertiaryContainer,
                borderRadius: KRadius.sm,
              ),
              child: Icon(KIcons.skill, color: scheme.onTertiaryContainer),
            ),
            const KGap(KSpace.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(name, style: theme.textTheme.titleMedium),
                  ),
                  Text(
                    [
                      if (author.isNotEmpty) author,
                      l10n.aiSetStoreByline(version),
                      if (size case final size?) formatPackageSize(size),
                    ].join(' · '),
                    style: secondary,
                  ),
                  if (repository case final repository?)
                    Text(l10n.aiSetStoreFrom(repository), style: secondary),
                ],
              ),
            ),
          ],
        ),
        if (description.isNotEmpty) ...[
          const KGap(KSpace.x3),
          Text(description, style: theme.textTheme.bodyMedium),
        ],
      ],
    );
  }
}

/// "Công cụ được dùng": one row per tool group the skill names a tool of, then
/// one per name Hilody does not have.
class SkillToolsBlock extends ConsumerWidget {
  const SkillToolsBlock({super.key, required this.tools});

  final List<String> tools;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final registry = ref.watch(aiToolRegistryProvider);
    final changesData = ref.watch(skillToolChangesDataProvider);
    final names = tools.toSet();
    final (:groups, :unknown) = groupSkillTools(registry, names);
    return SetupSection(
      title: Text(l10n.aiSetStoreToolsTitle),
      children: [
        if (names.isEmpty) SetupNote(child: Text(l10n.aiSetSkillToolsNone)),
        for (final (:group, :chosen, total: _) in groups)
          if (chosen > 0)
            _row(
              icon: aiToolGroupTexts(l10n, group).icon,
              title: aiToolGroupTexts(l10n, group).title,
              state: !ref.watch(aiToolGroupProvider(group))
                  ? l10n.aiSetSkillToolOff
                  : group == AiToolGroup.onlineSources
                  ? l10n.aiSetStoreToolOnline
                  : names.any(
                      (n) =>
                          registry.byName(n)?.group == group && changesData(n),
                    )
                  ? l10n.aiSetSkillToolWrite
                  : l10n.aiSetSkillToolRead,
            ),
        for (final name in unknown)
          _row(
            icon: KIcons.info,
            title: name,
            state: l10n.aiSetSkillToolUnknown,
          ),
      ],
    );
  }

  Widget _row({
    required IconData icon,
    required String title,
    required String state,
  }) => MergeSemantics(
    child: SetupRowFrame(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(state),
    ),
  );
}

/// "Dữ liệu gửi kèm": what the variables of [instructions] send. Nothing
/// without a variable.
class SkillDataBlock extends StatelessWidget {
  const SkillDataBlock({super.key, required this.instructions});

  final String instructions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final variables = skillVariables(instructions);
    if (variables.isEmpty) return const SizedBox.shrink();
    return SetupSection(
      title: Text(l10n.aiSetStoreDataTitle),
      children: [
        SetupNote(
          child: Text(
            [for (final v in variables) variableDescription(l10n, v)]
                .join(' · '),
          ),
        ),
      ],
    );
  }
}

/// The author's words as they will be sent: plain selectable text, no Markdown
/// and no link. [full] false shows the start and "Xem toàn bộ".
class SkillInstructionsBlock extends StatelessWidget {
  const SkillInstructionsBlock({
    super.key,
    required this.instructions,
    required this.full,
    required this.onShowAll,
  });

  static const _collapsedLines = 6;

  final String instructions;
  final bool full;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SetupSection(
      title: Text(l10n.aiSetSkillInsTitle),
      children: [
        Padding(
          padding: const EdgeInsets.all(KSpace.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectionArea(
                child: Text(
                  instructions,
                  maxLines: full ? null : _collapsedLines,
                  overflow: full ? null : TextOverflow.fade,
                ),
              ),
              if (!full)
                TextButton(
                  onPressed: onShowAll,
                  child: Text(l10n.aiSetStoreShowAll),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The line under the instructions about whose words they are.
class SkillFootNote extends StatelessWidget {
  const SkillFootNote({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(KIcons.clipping, size: KIconSize.xs, color: color),
        const KGap(KSpace.x2),
        Expanded(
          child: Text(
            AppLocalizations.of(context).aiSetStoreFoot,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// The red strip of a new version that has to be read first.
class SkillReviewNotice extends ConsumerWidget {
  const SkillReviewNotice({super.key, required this.changes});

  /// Names listed before "and {n} more": a new version may add 64.
  static const _shown = 6;

  final StoreSkillChanges changes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final registry = ref.watch(aiToolRegistryProvider);
    final changesData = ref.watch(skillToolChangesDataProvider);
    // A group once, with the riskier of its new tools.
    final groups = <AiToolGroup, bool>{};
    final unknown = <String>[];
    for (final name in changes.tools) {
      final group = registry.byName(name)?.group;
      if (group == null) {
        unknown.add('$name (${l10n.aiSetSkillToolUnknown})');
      } else {
        groups[group] = (groups[group] ?? false) || changesData(name);
      }
    }
    final tools = [
      for (final MapEntry(:key, :value) in groups.entries)
        '${aiToolGroupTexts(l10n, key).title} '
            '(${value ? l10n.aiSetSkillToolWrite : l10n.aiSetSkillToolRead})',
      ...unknown,
    ];
    String list(List<String> items) => [
      ...items.take(_shown),
      if (items.length > _shown)
        l10n.aiSetStoreReviewMore(items.length - _shown),
    ].join(' · ');
    return KInlineNotice(
      icon: KIcons.info,
      tone: KInlineNoticeTone.errorFilled,
      title: l10n.aiSetStoreReviewTitle,
      message: [
        if (tools.isNotEmpty) l10n.aiSetStoreReviewTools(list(tools)),
        if (changes.variables.isNotEmpty)
          l10n.aiSetStoreReviewData(
            list([
              for (final v in changes.variables) variableDescription(l10n, v),
            ]),
          ),
        if (changes.instructions) l10n.aiSetStoreReviewInstructions,
      ].join('\n'),
    );
  }
}

/// In place of the instructions of a skill not installed: loading, or why the
/// file cannot be shown.
class SkillLoadState extends StatelessWidget {
  const SkillLoadState({
    super.key,
    required this.problem,
    required this.onRetry,
  });

  /// Null while loading.
  final StoreSkillProblem? problem;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final problem = this.problem;
    if (problem == null) {
      return Padding(
        padding: const EdgeInsets.all(KSpace.x8),
        child: Column(
          spacing: KSpace.x3,
          children: [const KSpinner(), Text(l10n.aiSetStoreLoading)],
        ),
      );
    }
    final (icon, message, retry) = switch (problem) {
      StoreSkillProblem.network => (
        KIcons.offlineNetwork,
        l10n.aiSetStoreLoadNetwork,
        true,
      ),
      StoreSkillProblem.notFound ||
      StoreSkillProblem.refused ||
      StoreSkillProblem.changed => (
        KIcons.noMedia,
        l10n.aiSetStoreLoadFile,
        true,
      ),
      StoreSkillProblem.unreadable || StoreSkillProblem.needsNewerApp => (
        KIcons.errorCircle,
        l10n.aiSetStoreLoadUnusable,
        false,
      ),
      // The last two do not happen to a read: a missing skill leaves the page.
      StoreSkillProblem.storage ||
      StoreSkillProblem.gone ||
      StoreSkillProblem.alreadyNewest => (
        KIcons.warning,
        l10n.aiSetStoreLoadStorage,
        true,
      ),
    };
    return Padding(
      padding: const EdgeInsets.all(KSpace.x6),
      child: Column(
        spacing: KSpace.x3,
        children: [
          Icon(
            icon,
            size: KIconSize.hero,
            color: Theme.of(context).disabledColor,
          ),
          Text(message, textAlign: TextAlign.center),
          if (retry) KErrorAction(label: l10n.pluginsRetry, onPressed: onRetry),
        ],
      ),
    );
  }
}
