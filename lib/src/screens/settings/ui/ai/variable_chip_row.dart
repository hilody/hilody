import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/variables/variable_catalog.dart';
import '../../../../ai/ui/ai_builtin_texts.dart';

/// "Chèn biến": one chip per variable, without the ones in [exclude].
class VariableChipRow extends StatelessWidget {
  const VariableChipRow({
    super.key,
    required this.onInsert,
    this.exclude = const {},
  });

  final ValueChanged<AiVariable> onInsert;
  final Set<AiVariable> exclude;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: l10n.aiSetEdVars,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                KIcons.variable,
                size: KIconSize.xs,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: KSpace.x1),
              Text(
                '${l10n.aiSetEdVars}:',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          for (final v in variableCatalog)
            if (!exclude.contains(v))
              Tooltip(
                message: variableDescription(l10n, v),
                child: KChip.token(
                  label: Text(variableToken(v)),
                  semanticLabel: variableToken(v),
                  onTap: () => onInsert(v),
                ),
              ),
        ],
      ),
    );
  }
}
