import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/permission.dart';
import '../../state/chat_session.dart';
import '../../state/chat_view/composer_view.dart';
import '../auto_mode_confirm.dart';
import '../chat_auto_confirm_provider.dart';
import 'chat_plugin_icon.dart';
import 'model_picker.dart';
import 'permission_picker.dart';
import 'plugin_picker.dart';

/// "Tuỳ chọn cho cuộc này": the AI service, the model and the permission of the
/// open chat (a sheet on the phone, a panel on [anchor] on desktop). The
/// pickers of the first two open on top of it.
Future<void> showChatOptions(
  BuildContext context, {
  required GlobalKey anchor,
}) => showPickerFrame<void>(
  context,
  anchor: anchor,
  panelConstraints: const BoxConstraints.tightFor(
    width: KLayout.anchoredPickerMaxWidth,
  ),
  body: (_, {compact = false}) =>
      _ChatOptions(anchor: anchor, compact: compact),
);

class _ChatOptions extends ConsumerStatefulWidget {
  const _ChatOptions({required this.anchor, required this.compact});

  final GlobalKey anchor;
  final bool compact;

  @override
  ConsumerState<_ChatOptions> createState() => _ChatOptionsState();
}

class _ChatOptionsState extends ConsumerState<_ChatOptions> {
  /// Blocks a second tap while "Tự động" is being confirmed.
  bool _asking = false;

  Future<void> _setPermission(AiPermission value) async {
    if (_asking || value == ref.read(composerViewProvider).permission) return;
    final session = ref.read(chatSessionProvider.notifier);
    if (value == AiPermission.auto) {
      final confirm = ref.read(chatAutoModeConfirmProvider);
      setState(() => _asking = true);
      final bool ok;
      try {
        ok = await confirm(context, ref, scope: AutoModeScope.conversation);
      } finally {
        if (mounted) setState(() => _asking = false);
      }
      if (!ok) return;
    }
    await session.setPermission(value);
  }

  /// The store is a new page: the panel goes first.
  void _leaveForStore() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final compact = widget.compact;
    final view = ref.watch(composerViewProvider);
    final plugin = view.plugin;
    final gone = !view.fieldEditable;
    Widget value(String text, {Widget? icon}) => Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (icon != null) ...[icon, const KGap(KSpace.x2)],
        Flexible(child: Text(text, textAlign: TextAlign.end)),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x6,
            KSpace.x4,
            KSpace.x6,
            KSpace.x2,
          ),
          child: Semantics(
            header: true,
            child: Text(
              l10n.aiChatOptionsTitle,
              style: pickerTitleStyle(theme.textTheme, compact: compact),
            ),
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: KSpace.x2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SelectionRow.action(
                  title: Text(l10n.aiChatPluginPickerTitle),
                  subtitle: plugin == null || gone
                      ? value(l10n.aiChatOptionsPickService)
                      : value(
                          plugin.name,
                          icon: ChatPluginIcon(
                            installId: plugin.installId,
                            size: KIconSize.xs,
                          ),
                        ),
                  detailAtEnd: true,
                  opensMore: true,
                  enabled: view.pluginPickerEnabled,
                  onTap: () => showPluginPicker(
                    context,
                    ref,
                    anchor: widget.anchor,
                    stacked: true,
                    onLeave: _leaveForStore,
                  ),
                ),
                SelectionRow.action(
                  title: Text(l10n.aiChatOptionsModel),
                  subtitle: gone
                      ? null
                      : value(
                          view.modelNeeded || view.model == null
                              ? l10n.aiChatModelNeeded
                              : view.model!,
                        ),
                  detailAtEnd: true,
                  opensMore: true,
                  enabled: view.modelPickerEnabled && plugin != null,
                  onTap: () => showModelPicker(
                    context,
                    ref,
                    anchor: widget.anchor,
                    stacked: true,
                  ),
                ),
                Divider(height: KSpace.x2, color: scheme.outlineVariant),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    KSpace.x6,
                    KSpace.x2,
                    KSpace.x6,
                    KSpace.x1,
                  ),
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.aiSetPermTitle,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                for (final p in AiPermission.values)
                  SelectionRow(
                    dense: compact,
                    title: Text(permissionName(l10n, p)),
                    subtitle: Text(permissionDescription(l10n, p)),
                    leading: Icon(
                      permissionIcon(p),
                      size: compact ? KIconSize.sm : KIconSize.md,
                    ),
                    selected: view.permission == p,
                    enabled: view.permissionPickerEnabled && !_asking,
                    onTap: () => _setPermission(p),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
