import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/variables/variable_catalog.dart';
import '../ai_builtin_texts.dart';

/// The variables the user can insert after typing `{{`, listed above the
/// message box. [selected] is the row Enter would insert; null tints none.
///
/// Each row shows the name and its one-line description.
class VariableList extends StatelessWidget {
  const VariableList({
    super.key,
    required this.items,
    required this.selected,
    required this.onChoose,
  });

  final List<AiVariable> items;
  final int? selected;
  final ValueChanged<AiVariable> onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KSuggestionList<AiVariable>(
      semanticLabel: l10n.aiChatVarListLabel,
      title: l10n.aiChatVarListTitle,
      selected: selected,
      onChoose: onChoose,
      items: [
        for (final variable in items)
          KSuggestion(
            value: variable,
            title: '{{${variable.name}}}',
            subtitle: variableDescription(l10n, variable),
            code: true,
          ),
      ],
    );
  }
}
