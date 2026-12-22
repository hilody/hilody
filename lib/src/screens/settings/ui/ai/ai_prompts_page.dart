import 'package:flutter/widgets.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'ai_prompts_section.dart';

/// Settings › AI chat › Prompt templates.
class AiPromptsPage extends StatelessWidget {
  const AiPromptsPage({super.key});

  @override
  Widget build(BuildContext context) => SettingsScaffold(
    title: AppLocalizations.of(context).aiSetPromptsTitle,
    parentPath: SettingsPaths.ai,
    children: const [AiPromptsSection()],
  );
}
