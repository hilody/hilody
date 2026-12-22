import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Row height of the mockup's `.lrow`.
const double _rowHeight = 52;

/// `[<nhãn>] [switch] [<lựa chọn> ▾]`, shared by the translation and the
/// transliteration rows so their switches line up.
class TranslateSwitchRow extends StatelessWidget {
  const TranslateSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.switchLabel,
    required this.onChanged,
    required this.choice,
    required this.choiceLabel,
    required this.onChoose,
    this.labelTooltip,
    this.switchTooltip,
  });

  /// The read-only left half.
  final String label;
  final String? labelTooltip;
  final String? switchTooltip;

  final bool value;
  final String switchLabel;
  final ValueChanged<bool> onChanged;

  /// The text of the ▾ button and what a screen reader says for it. Null
  /// leaves its place empty.
  final String? choice;
  final String choiceLabel;

  /// Null dims the ▾ button.
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Both halves use the same role; the mockup's 14 / 14.5 px both map here.
    final text = theme.textTheme.bodyMedium;
    final enabled = onChoose != null;
    Widget name = SizedBox(
      height: KSpace.x8,
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: text?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
    if (labelTooltip case final message?) {
      name = Tooltip(message: message, child: name);
    }
    Widget toggle = KSwitch(
      value: value,
      semanticLabel: switchLabel,
      onChanged: onChanged,
    );
    if (switchTooltip case final message?) {
      // The switch already says it as its label.
      toggle = Tooltip(
        message: message,
        excludeFromSemantics: true,
        child: toggle,
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _rowHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.x4,
          vertical: KSpace.x1,
        ),
        // Two halves of equal width around the switch, so the switch sits at
        // the centre of the row.
        child: Row(
          spacing: KSpace.x2,
          children: [
            Expanded(child: name),
            toggle,
            Expanded(
              child: choice == null
                  ? const SizedBox.shrink()
                  : Semantics(
                      label: choiceLabel,
                      excludeSemantics: true,
                      button: true,
                      enabled: enabled,
                      onTap: onChoose,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size.fromHeight(KSpace.x8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: KSpace.x2,
                          ),
                          foregroundColor: scheme.onSurface,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: onChoose,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                choice!,
                                // A long style name wraps before it is cut.
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: text?.copyWith(
                                  color: enabled
                                      ? scheme.onSurface
                                      : theme.disabledColor,
                                ),
                              ),
                            ),
                            const KGap(KSpace.x1),
                            Icon(
                              KIcons.collapse,
                              size: KIconSize.md,
                              color: enabled
                                  ? scheme.onSurfaceVariant
                                  : theme.disabledColor,
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
