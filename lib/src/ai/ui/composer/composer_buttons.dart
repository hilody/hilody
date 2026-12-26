import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/permission.dart';
import '../../state/chat_view/composer_skill.dart';
import '../../state/chat_view/composer_view.dart';
import 'chat_plugin_icon.dart';
import 'options_panel.dart';
import 'permission_picker.dart';
import 'send_button.dart';
import 'skill_picker.dart';

/// The button row under the field: the chat's options (service, model and
/// permission in one button), then Send / Stop.
class ComposerButtons extends ConsumerStatefulWidget {
  const ComposerButtons({
    super.key,
    required this.view,
    required this.onSend,
    required this.onStop,
  });

  final ComposerView view;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  ConsumerState<ComposerButtons> createState() => _ComposerButtonsState();
}

class _ComposerButtonsState extends ConsumerState<ComposerButtons> {
  final _skillKey = GlobalKey();

  /// The skill button: a light icon, the tonal disc of the same box while a
  /// skill is chosen.
  Widget _skillButton(AppLocalizations l10n, ColorScheme scheme) {
    final skill = ref.watch(composerSkillProvider).value;
    final open = widget.view.skillPickerEnabled
        ? () => showSkillPicker(context, ref, anchor: _skillKey)
        : null;
    if (skill == null) {
      return KIconButton(
        icon: KIcons.skillSlash,
        tooltip: l10n.aiChatSkillButtonTooltip,
        onPressed: open,
      );
    }
    return KIconButton.yieldSpace(
      child: IconButton.filledTonal(
        tooltip: l10n.aiChatSkillButtonActive(skill.name),
        isSelected: true,
        onPressed: open,
        iconSize: KIconSize.md,
        style: IconButton.styleFrom(
          backgroundColor: open == null ? null : scheme.tertiaryContainer,
          foregroundColor: open == null ? null : scheme.onTertiaryContainer,
          fixedSize: const Size.square(KIconSize.md + 2 * KSpace.x2),
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: const Icon(KIcons.skillSlash),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: _OptionsButton(view: view),
          ),
        ),
        if (view.fieldEditable)
          KeyedSubtree(
            key: _skillKey,
            child: _skillButton(
              AppLocalizations.of(context),
              Theme.of(context).colorScheme,
            ),
          ),
        SendButton(
          action: view.action,
          canSend: view.canSend,
          toolsRunning: view.toolsRunning,
          onSend: widget.onSend,
          onStop: widget.onStop,
        ),
      ],
    );
  }
}

class _OptionsButton extends StatefulWidget {
  const _OptionsButton({required this.view});

  final ComposerView view;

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
    final service = gone
        ? l10n.aiChatPluginGone
        : plugin?.name ?? l10n.aiChatActionPickPlugin;
    final label =
        '${l10n.aiChatOptionsTitle}: $service · $text · '
        '${l10n.aiChatPermissionLabel(permissionName(l10n, view.permission))}';
    // Locked while a turn runs: nothing in the panel could be changed.
    final open = view.permissionPickerEnabled
        ? () => showChatOptions(context, anchor: _key)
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
