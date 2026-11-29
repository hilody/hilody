import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// No streaming plugin is installed: one sentence and the way to add one.
class SourcesSheetEmpty extends StatelessWidget {
  const SourcesSheetEmpty({super.key, required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KEmpty(
      icon: KIcons.online,
      message: l10n.onlineSourcesEmpty,
      actions: [
        FilledButton.icon(
          onPressed: onAdd,
          icon: const Icon(KIcons.add),
          label: Text(l10n.onlineAddSource),
        ),
      ],
    );
  }
}
