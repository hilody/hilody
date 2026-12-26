import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart'
    show ErrorDescription, FlutterError, FlutterErrorDetails, ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../app_snack_bar.dart';
import '../k_focus_ink_well.dart';
import '../k_gap.dart';
import '../k_row_edges.dart';
import '../k_spinner.dart';

/// Thrown by [KMenuAction.onLoad] when what it loads could not be had: the
/// bar says [KMenuAction.loadFailedLabel] over the menu.
class KMenuLoadFailed implements Exception {
  const KMenuLoadFailed();
}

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
    this.onLoad,
    this.busyLabel,
    this.loadFailedLabel,
    this.disabledReason,
    this.on,
    this.onIcon,
    this.onLabel,
    this.onTooltip,
    this.closesOnTap,
  }) : assert(
         onPressed != null ||
             onRunOver != null ||
             onLoad != null ||
             disabledReason != null,
         'provide onPressed, onRunOver, onLoad, or disabledReason',
       ),
       assert(
         onLoad == null || (busyLabel != null && loadFailedLabel != null),
         'a loading action says what it is doing and what failed',
       );

  final IconData icon;

  /// Short label of one or two words.
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Runs over the open menu (keeping the menu open underneath). When the
  /// returned future resolves to true, the menu closes once.
  final Future<bool> Function()? onRunOver;

  /// Loads what the action needs while the menu stays usable: the slot shows
  /// a spinner and takes no second tap. The future gives the step to run as
  /// [onRunOver] does, or null when there is nothing left to do. That step is
  /// dropped when the menu was closed or covered meanwhile.
  final Future<Future<bool> Function()?> Function()? onLoad;

  /// What a screen reader adds to the name while [onLoad] runs.
  final String? busyLabel;

  /// Shown over the menu when [onLoad] fails.
  final String? loadFailedLabel;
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
class KMenuActionBar extends StatefulWidget {
  const KMenuActionBar({
    super.key,
    required this.actions,
    required this.onActivate,
    this.onToggle,
    this.onRunOver,
    this.onNotice,
  });

  final List<KMenuAction> actions;
  final ValueChanged<VoidCallback> onActivate;
  final ValueChanged<VoidCallback>? onToggle;
  final ValueChanged<Future<bool> Function()>? onRunOver;

  /// Shows [KMenuAction.loadFailedLabel]; null shows a plain snack bar.
  final ValueChanged<String>? onNotice;

  @override
  State<KMenuActionBar> createState() => _KMenuActionBarState();
}

class _KMenuActionBarState extends State<KMenuActionBar> {
  /// The slots whose [KMenuAction.onLoad] is running.
  final _busy = <int>{};

  Future<void> _load(int slot, KMenuAction action) async {
    if (!_busy.add(slot)) return;
    setState(() {});
    Future<bool> Function()? next;
    try {
      next = await action.onLoad!();
    } on Object catch (error, stack) {
      if (error is! KMenuLoadFailed) {
        _report(error, stack, 'while running a KMenuAction.onLoad callback');
      }
      if (mounted) {
        final notice = widget.onNotice;
        final message = action.loadFailedLabel!;
        notice == null ? showAppSnackBar(context, message) : notice(message);
      }
    }
    if (!mounted) return;
    setState(() => _busy.remove(slot));
    if (next == null) return;
    final over = widget.onRunOver;
    over == null ? unawaited(_runOverFallback(next)) : over(next);
  }

  @override
  Widget build(BuildContext context) {
    final actions = widget.actions;
    final onActivate = widget.onActivate;
    final onToggle = widget.onToggle;
    final onRunOver = widget.onRunOver;
    assert(actions.isNotEmpty && actions.length <= 5);
    final mobile = kHostIsSheet(context);
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelSmall!;
    final font = style.fontSize!;
    final large = MediaQuery.textScalerOf(context).scale(font) > font;
    final height = mobile ? KLayout.minTarget : KLayout.minTargetDesktop;
    Widget tile(int slot, KMenuAction action, bool? selected) {
      final busy = _busy.contains(slot);
      final active = selected == true;
      final label = active ? action.onLabel ?? action.label : action.label;
      final tooltip = active
          ? action.onTooltip ?? action.tooltip
          : action.tooltip;
      final reason = action.disabledReason;
      final name = reason != null
          ? '$tooltip, $reason'
          : busy
          ? '$tooltip, ${action.busyLabel}'
          : tooltip;
      final closes = selected == null || (action.closesOnTap?.call() ?? false);
      final VoidCallback? tap = reason != null || busy
          ? null
          : action.onLoad != null
          ? () => unawaited(_load(slot, action))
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
            opacity: tap == null && !busy ? .5 : 1,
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
                      if (busy)
                        const KSpinner(size: KIconSize.md)
                      else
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
                    ? tile(i, action, null)
                    : ValueListenableBuilder<bool>(
                        valueListenable: action.on!,
                        builder: (_, value, _) => tile(i, action, value),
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
    _report(error, stack, 'while running a KMenuAction.onRunOver callback');
  }
}

void _report(Object error, StackTrace stack, String context) {
  FlutterError.reportError(
    FlutterErrorDetails(
      exception: error,
      stack: stack,
      library: 'hilody_ui',
      context: ErrorDescription(context),
    ),
  );
}
