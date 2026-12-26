import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../store_frame/store_menu_rows.dart';
import '../skill_paths.dart';

/// The ⋮ menu of the skill store: Repository (N) · Làm mới tất cả.
Future<void> showSkillStoreMenu(
  BuildContext context, {
  required int repoCount,
  required VoidCallback onRefreshAll,
  required bool viaKeyboard,
}) {
  final router = GoRouter.of(context);
  return showKLayeredMenu(
    context,
    viaKeyboard: viaKeyboard,
    root: KMenuPage(
      groups: [
        storeRepositoryRows(
          AppLocalizations.of(context),
          repoCount: repoCount,
          onRepositories: () => router.push(SkillPaths.repositories),
          onRefreshAll: onRefreshAll,
        ),
      ],
    ),
  );
}
