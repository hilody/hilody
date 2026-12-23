import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/settings/tool_groups.dart';
import '../../../../ai/state/ai_settings_providers.dart';
import '../../../../ai/state/ai_skill_providers.dart';
import '../../settings_routes.dart';

/// The card of the AI chat page that opens its sub-pages, each row with the
/// state of what is behind it.
class AiSettingsSubPageRows extends ConsumerWidget {
  const AiSettingsSubPageRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (:count, :toFix) = ref.watch(aiPromptsSummaryProvider);
    final skills = ref.watch(aiSkillsSummaryProvider);
    return SetupCard(
      children: [
        SetupValueRow(
          icon: KIcons.advanced,
          title: Text(l10n.aiSetToolsTitle),
          value: Text(
            l10n.aiSetToolsState(
              ref.watch(aiToolsOnCountProvider),
              AiToolGroup.values.length,
            ),
          ),
          onTap: () => context.push(SettingsPaths.aiTools),
        ),
        SetupValueRow(
          icon: KIcons.skill,
          title: Text(l10n.aiSetSkillsTitle),
          // No list yet (or it could not be read): no state line, not "0".
          value: skills == null
              ? const SizedBox.shrink()
              : _state(
                  context,
                  skills.count == 0
                      ? l10n.aiSetSkillsNone
                      : l10n.aiSetSkillsCount(skills.count),
                  skills.toFix > 0 ? l10n.aiSetSkillsToFix(skills.toFix) : null,
                ),
          alert: (skills?.toFix ?? 0) > 0,
          alertLabel: l10n.aiSetSkillsAlert,
          onTap: () => context.push(SettingsPaths.aiSkills),
        ),
        SetupValueRow(
          icon: KIcons.promptTemplates,
          title: Text(l10n.aiSetPromptsTitle),
          value: _state(
            context,
            count == 0 ? l10n.aiSetPromptsNone : l10n.aiSetPromptsCount(count),
            toFix > 0 ? l10n.aiSetPromptsToFix(toFix) : null,
          ),
          alert: toFix > 0,
          alertLabel: l10n.aiSetPromptsAlert,
          onTap: () => context.push(SettingsPaths.aiPrompts),
        ),
      ],
    );
  }

  /// "14 skills · 2 to fix", the part to fix in the error colour.
  Widget _state(BuildContext context, String count, String? toFix) => Text.rich(
    TextSpan(
      text: count,
      children: [
        if (toFix != null) ...[
          const TextSpan(text: ' · '),
          TextSpan(
            text: toFix,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    ),
  );
}
