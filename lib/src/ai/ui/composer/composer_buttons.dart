import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/permission.dart';
import '../../state/chat_view/composer_view.dart';
import 'chat_plugin_icon.dart';
import 'options_panel.dart';
import 'permission_picker.dart';
import 'send_button.dart';

/// The button row under the field: the chat's options (service, model and
/// permission in one button), then Send / Stop.
class ComposerButtons extends StatelessWidget {
  const ComposerButtons({
    super.key,
    required this.view,
    required this.canSend,
    required this.onSend,
    required this.onStop,
    required this.holdOpen,
  });

  /// Keeps the box whole while the options panel is up.
  final Future<void> Function(Future<void> Function() open) holdOpen;

  final ComposerView view;

  /// Off also while there is nothing to send.
  final bool canSend;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: _OptionsButton(view: view, holdOpen: holdOpen),
          ),
        ),
        SendButton(
          action: view.action,
          canSend: canSend,
          toolsRunning: view.toolsRunning,
          onSend: onSend,
          onStop: onStop,
        ),
      ],
    );
  }
}

class _OptionsButton extends StatefulWidget {
  const _OptionsButton({required this.view, required this.holdOpen});

  final ComposerView view;
  final Future<void> Function(Future<void> Function() open) holdOpen;

  @override
  State<_OptionsButton> createState() => _OptionsButtonState();
}

class _OptionsButtonState extends State<_OptionsButton> {
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final view = widget.view;
    final plugin = view.plugin;
    final gone = !view.fieldEditable;
    final needed = view.modelNeeded || view.model == null;
    final text = gone
        ? l10n.aiChatOptionsPickService
        : needed
        ? l10n.aiChatModelNeeded
        : view.model!;
    // "Plugin removed · choose another" already says what [text] would.
    final service = plugin != null
        ? '${plugin.name} · $text'
        : gone
        ? l10n.aiChatPluginGone
        : '${l10n.aiChatActionPickPlugin} · $text';
    final label =
        '${l10n.aiChatOptionsTitle}: $service · '
        '${l10n.aiChatPermissionLabel(permissionName(l10n, view.permission))}';
    // Locked while a turn runs: nothing in the panel could be changed.
    final open = view.permissionPickerEnabled
        ? () => widget.holdOpen(() => showChatOptions(context, anchor: _key))
        : null;
    return KeyedSubtree(
      key: _key,
      child: Semantics(
        button: true,
        label: label,
        enabled: open != null,
        onTap: open,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: TextButton(
            onPressed: open,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
              foregroundColor: gone || view.modelNeeded
                  ? scheme.primary
                  : scheme.onSurfaceVariant,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ChatPluginIcon(
                  installId: plugin?.installId,
                  removed: gone && plugin == null,
                  size: KIconSize.sm,
                ),
                const KGap(KSpace.x2),
                Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
                if (view.permission == AiPermission.auto) ...[
                  const KGap(KSpace.x2),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.tertiaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(KSpace.x1),
                      child: Icon(
                        permissionIcon(AiPermission.auto),
                        size: KIconSize.xs,
                        color: scheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                ],
                const KGap(KSpace.x1),
                const Icon(KIcons.collapse, size: KIconSize.xs),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
