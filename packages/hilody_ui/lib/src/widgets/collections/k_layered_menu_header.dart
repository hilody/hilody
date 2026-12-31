import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import 'k_menu_row.dart';
import '../k_icon_button.dart';

/// Header of a menu's root page. A plain widget when the page has no action;
/// else a button with a `›`: [KMenuPage.onHeaderTap] runs [onTap] and keeps
/// the menu open.
class KMenuHeader extends StatelessWidget {
  const KMenuHeader({
    super.key,
    required this.page,
    required this.onTap,
    required this.onActivate,
    required this.onStay,
    this.onRunOver,
  });
  final ValueChanged<VoidCallback> onActivate;
  final ValueChanged<VoidCallback> onStay;
  final ValueChanged<Future<bool> Function()>? onRunOver;

  final KMenuPage page;

  /// Runs [KMenuPage.onHeaderTap] with the menu's keyboard mode; null when the
  /// page has none.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final header = page.header!;
    final tap = onTap;
    final content = tap == null
        ? header
        : Semantics(
            container: true,
            button: true,
            hint: page.headerHint,
            child: InkWell(
              borderRadius: KRadius.sm,
              onTap: tap,
              child: Row(
                children: [
                  Expanded(child: header),
                  Icon(
                    KIcons.chevronRight,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          );
    final action = page.headerAction;
    if (action == null) return content;
    Widget button() => KIconButton(
      icon: action.icon,
      selected: action.on?.value,
      selectedIcon: action.onIcon,
      tooltip: action.name,
      // A 48 dp target: the title beside it opens another page.
      padding: const EdgeInsets.all(KSpace.x3),
      onPressed: action.handler(
        onActivate: onActivate,
        onToggle: onStay,
        onRunOver: onRunOver,
        menu: context,
      ),
    );
    return Row(
      children: [
        Expanded(child: content),
        if (action.on == null)
          button()
        else
          ValueListenableBuilder<bool>(
            valueListenable: action.on!,
            builder: (_, _, _) => button(),
          ),
      ],
    );
  }
}

/// Alt+Enter on a root page with [KMenuPage.onHeaderTap] runs [onTrigger]
/// (or `page.onHeaderTap(true)` when omitted) as a keyboard activation. Key
/// repeat is ignored, so holding the keys opens the target once.
Map<ShortcutActivator, VoidCallback> kMenuHeaderBindings({
  required KMenuPage page,
  required bool sub,
  VoidCallback? onTrigger,
}) {
  final tap = page.onHeaderTap;
  if (sub || tap == null) return const {};
  return {
    const SingleActivator(
      LogicalKeyboardKey.enter,
      alt: true,
      includeRepeats: false,
    ): onTrigger ?? () => tap(true),
  };
}
