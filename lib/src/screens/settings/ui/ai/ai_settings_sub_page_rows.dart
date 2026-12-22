import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/settings/tool_groups.dart';
import '../../../../ai/state/ai_settings_providers.dart';
import '../../settings_routes.dart';

/// The card of the AI chat page that opens its sub-pages, each row with the
/// state of what is behind it.
class AiSettingsSubPageRows extends ConsumerWidget {
  const AiSettingsSubPageRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (:count, :toFix) = ref.watch(aiPromptsSummaryProvider);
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
          icon: KIcons.promptTemplates,
          title: Text(l10n.aiSetPromptsTitle),
          value: Text.rich(
            TextSpan(
              text: count == 0
                  ? l10n.aiSetPromptsNone
                  : l10n.aiSetPromptsCount(count),
              children: [
                if (toFix > 0) ...[
                  const TextSpan(text: ' · '),
                  TextSpan(
                    text: l10n.aiSetPromptsToFix(toFix),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          alert: toFix > 0,
          alertLabel: l10n.aiSetPromptsAlert,
          onTap: () => context.push(SettingsPaths.aiPrompts),
        ),
      ],
    );
  }
}
