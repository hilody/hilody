import 'package:flutter/widgets.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'ai_tools_section.dart';

/// Settings › AI chat › Tools.
class AiToolsPage extends StatelessWidget {
  const AiToolsPage({super.key});

  @override
  Widget build(BuildContext context) => SettingsScaffold(
    title: AppLocalizations.of(context).aiSetToolsTitle,
    parentPath: SettingsPaths.ai,
    children: const [AiToolsSection()],
  );
}
