import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart'
    show ErrorDescription, FlutterError, FlutterErrorDetails, ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_focus_ink_well.dart';
import '../k_gap.dart';
import '../k_row_edges.dart';

/// One fixed footer slot. Supply [on] for an in-place toggle, [onRunOver] for
/// an action that opens a stacked modal over the menu, and [disabledReason] to
/// keep an unavailable action in its usual position.
class KMenuAction {
  const KMenuAction({
    required this.icon,
    required this.label,
    required this.tooltip,
    this.onPressed,
    this.onRunOver,
    this.disabledReason,
    this.on,
    this.onIcon,
    this.onLabel,
    this.onTooltip,
    this.closesOnTap,
  }) : assert(
         onPressed != null || onRunOver != null || disabledReason != null,
         'provide onPressed, onRunOver, or disabledReason',
       );

  final IconData icon;

  /// Short label of one or two words.
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Runs over the open menu (keeping the menu open underneath). When the
  /// returned future resolves to true, the menu closes once.
  final Future<bool> Function()? onRunOver;
  final String? disabledReason;
  final ValueListenable<bool>? on;
  final IconData? onIcon;
  final String? onLabel;
  final String? onTooltip;

  /// When set on a toggle action ([on] != null) and returning true when the
  /// tile builds (re-evaluated whenever [on] changes), the menu closes once
  /// before running [onPressed] (e.g. un-favoriting an online song opens a
  /// confirmation dialog).
  final bool Function()? closesOnTap;
}

/// Fixed slots. The menu owns [onActivate] so all non-toggle controls share
/// its single close guard.
class KMenuActionBar extends StatelessWidget {
  const KMenuActionBar({
    super.key,
    required this.actions,
    required this.onActivate,
    this.onToggle,
    this.onRunOver,
  });

  final List<KMenuAction> actions;
  final ValueChanged<VoidCallback> onActivate;
  final ValueChanged<VoidCallback>? onToggle;
  final ValueChanged<Future<bool> Function()>? onRunOver;

  @override
  Widget build(BuildContext context) {
    assert(actions.isNotEmpty && actions.length <= 5);
    final mobile = kHostIsSheet(context);
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelSmall!;
    final font = style.fontSize!;
    final large = MediaQuery.textScalerOf(context).scale(font) > font;
    final height = mobile ? KLayout.minTarget : KLayout.minTargetDesktop;
    Widget tile(KMenuAction action, bool? selected) {
      final active = selected == true;
      final label = active ? action.onLabel ?? action.label : action.label;
      final tooltip = active
          ? action.onTooltip ?? action.tooltip
          : action.tooltip;
      final reason = action.disabledReason;
      final name = reason == null ? tooltip : '$tooltip, $reason';
      final closes = selected == null || (action.closesOnTap?.call() ?? false);
      final VoidCallback? tap = reason != null
          ? null
          : action.onRunOver != null
          ? (onRunOver == null
                ? () => unawaited(_runOverFallback(action.onRunOver!))
                : () => onRunOver!(action.onRunOver!))
          : action.onPressed == null
          ? null
          : closes
          ? () => onActivate(action.onPressed!)
          : onToggle == null
          ? action.onPressed
          : () => onToggle!(action.onPressed!);
      return Tooltip(
        message: name,
        excludeFromSemantics: true,
        child: Semantics(
          container: true,
          excludeSemantics: true,
          label: name,
          button: true,
          enabled: tap != null,
          selected: selected,
          onTap: tap,
          child: Opacity(
            opacity: tap == null ? .5 : 1,
            child: Material(
              color: mobile
                  ? scheme.surfaceContainerHigh
                  : scheme.surfaceContainerLowest,
              borderRadius: KRadius.md,
              clipBehavior: Clip.antiAlias,
              child: KFocusInkWell(
                borderRadius: KRadius.md,
                onTap: tap,
                child: Container(
                  constraints: BoxConstraints(minHeight: height + KSpace.x3),
                  padding: const EdgeInsets.symmetric(vertical: KSpace.x1),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        active ? action.onIcon ?? action.icon : action.icon,
                        size: KIconSize.md,
                        color: active
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      const KGap(KSpace.x1),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: KSpace.x1,
                        children: [
                          for (final word in large ? label.split(' ') : [label])
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                word,
                                style: style,
                                maxLines: 1,
                                softWrap: false,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.x3,
        vertical: KSpace.x2,
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, action) in actions.indexed) ...[
              if (i > 0) const KGap(KSpace.x2),
              Expanded(
                child: action.on == null
                    ? tile(action, null)
                    : ValueListenableBuilder<bool>(
                        valueListenable: action.on!,
                        builder: (_, value, _) => tile(action, value),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> _runOverFallback(Future<bool> Function() run) async {
  try {
    await run();
  } on Object catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'hilody_ui',
        context: ErrorDescription(
          'while running a KMenuAction.onRunOver callback',
        ),
      ),
    );
  }
}
