import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// "Tiện ích · N", the plugin store button and ✕. The ✕ takes the first
/// keyboard focus, so Enter / Esc / ↓ work as soon as the sheet opens.
class SourcesSheetHeader extends StatelessWidget {
  const SourcesSheetHeader({
    super.key,
    required this.count,
    required this.onStore,
    required this.onClose,
  });

  /// Null while the list is unknown: no count is shown.
  final int? count;
  final VoidCallback onStore;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: KSpace.x6,
        end: KSpace.x2,
      ),
      child: SizedBox(
        height: 60,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text.rich(
                  TextSpan(
                    text: l10n.onlineSourcesTitle,
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    children: [
                      if (count != null)
                        TextSpan(
                          text: ' ${l10n.onlineSourcesCount(count!)}',
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            KIconButton(
              icon: KIcons.pluginStore,
              tooltip: l10n.onlineSourcesStore,
              onPressed: onStore,
            ),
            KIconButton(
              icon: KIcons.close,
              tooltip: l10n.onlineSourcesClose,
              autofocus: true,
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}
