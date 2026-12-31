import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart'
    show ErrorDescription, FlutterError, FlutterErrorDetails, ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../app_snack_bar.dart';
import '../k_focus_ring.dart';
import '../k_focus_ink_well.dart';
import 'k_menu_row.dart';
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
    this.onStay,
    this.opens,
    this.liveLabel,
    this.liveTooltip,
    this.active,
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
         opens != null ||
             onStay != null ||
             onPressed != null ||
             onRunOver != null ||
             onLoad != null ||
             disabledReason != null,
         'provide opens, onStay, onPressed, onRunOver, onLoad, or disabledReason',
       ),
       assert(
         onLoad == null || (busyLabel != null && loadFailedLabel != null),
         'a loading action says what it is doing and what failed',
       );

  /// The row replaced by this tile, including the page it opens.
  final KMenuRow? opens;

  /// Header only. Runs instead of onPressed while the menu stays open.
  final void Function(BuildContext menu)? onStay;
  final ValueListenable<String>? liveLabel;
  final ValueListenable<String>? liveTooltip;
  final ValueListenable<bool>? active;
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

  String get name {
    final title =
        liveTooltip?.value ??
        (on?.value == true ? onTooltip ?? tooltip : tooltip);
    return disabledReason == null ? title : '$title, $disabledReason';
  }

  VoidCallback? handler({
    required ValueChanged<VoidCallback> onActivate,
    ValueChanged<VoidCallback>? onToggle,
    ValueChanged<Future<bool> Function()>? onRunOver,
    BuildContext? menu,
    VoidCallback? load,
    ValueChanged<KMenuRow>? onOpen,
  }) {
    if (disabledReason != null) return null;
    if (opens case final row?) {
      return row.active && onOpen != null ? () => onOpen(row) : null;
    }
    if (onLoad != null) return load;
    if (this.onRunOver case final run?) {
      return onRunOver == null
          ? () => unawaited(_runOverFallback(run))
          : () => onRunOver(run);
    }
    if ((on == null && onStay == null) || (closesOnTap?.call() ?? false)) {
      return onPressed == null ? null : () => onActivate(onPressed!);
    }
    final effect = menu != null && onStay != null
        ? () => onStay!(menu)
        : onPressed;
    return effect == null || onToggle == null ? effect : () => onToggle(effect);
  }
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
    this.onOpen,
    this.openRowId,
    this.onAttachRowNode,
    this.onDetachRowNode,
  });

  final ValueChanged<KMenuRow>? onOpen;
  final Object? openRowId;
  final void Function(Object, MenuRowFocusNode)? onAttachRowNode,
      onDetachRowNode;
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
  final _nodes = <Object, MenuRowFocusNode>{};

  void _syncNodes() {
    final ids = {
      for (final a in widget.actions)
        if (a.opens != null) menuRowId(a.opens!),
    };
    for (final id in _nodes.keys.toSet().difference(ids)) {
      final node = _nodes.remove(id)!;
      widget.onDetachRowNode?.call(id, node);
      node.dispose();
    }
    for (final id in ids.difference(_nodes.keys.toSet())) {
      final node = _nodes[id] = MenuRowFocusNode();
      widget.onAttachRowNode?.call(id, node);
    }
  }

  @override
  void initState() {
    super.initState();
    _syncNodes();
  }

  @override
  void didUpdateWidget(KMenuActionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncNodes();
  }

  @override
  void dispose() {
    _nodes.forEach((id, node) {
      widget.onDetachRowNode?.call(id, node);
      node.dispose();
    });
    super.dispose();
  }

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
      final active = selected == true || action.active?.value == true;
      final live = action.liveLabel?.value;
      final label = live != null && live.isNotEmpty
          ? live
          : selected == true
          ? action.onLabel ?? action.label
          : action.label;
      final name = busy ? '${action.name}, ${action.busyLabel}' : action.name;
      final tap = busy
          ? null
          : action.handler(
              onActivate: onActivate,
              onToggle: onToggle,
              onRunOver: onRunOver,
              onOpen: widget.onOpen,
              load: () => unawaited(_load(slot, action)),
            );
      final id = action.opens == null ? null : menuRowId(action.opens!);
      final node = _nodes[id];
      node?.openTile = tap;
      final open = id != null && id == widget.openRowId;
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
          expanded: id == null ? null : open,
          onTap: tap,
          child: Opacity(
            opacity: tap == null && !busy ? .5 : 1,
            child: Material(
              color: open && !mobile
                  ? scheme.secondaryContainer
                  : mobile
                  ? scheme.surfaceContainerHigh
                  : scheme.surfaceContainerLowest,
              borderRadius: KRadius.md,
              clipBehavior: Clip.antiAlias,
              child: _TileFocus(
                node: node,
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

    Widget slot(int i, KMenuAction action) {
      final live = <Listenable>[
        ?action.on,
        ?action.active,
        ?action.liveLabel,
        ?action.liveTooltip,
      ];
      if (live.isEmpty) return tile(i, action, null);
      return ListenableBuilder(
        listenable: Listenable.merge(live),
        builder: (_, _) => tile(i, action, action.on?.value),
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
              Expanded(child: slot(i, action)),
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

class _TileFocus extends StatelessWidget {
  const _TileFocus({
    required this.node,
    required this.onTap,
    required this.child,
  });
  final MenuRowFocusNode? node;
  final VoidCallback? onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final focus = node;
    if (focus == null) {
      return KFocusInkWell(
        borderRadius: KRadius.md,
        onTap: onTap,
        child: child,
      );
    }
    return ListenableBuilder(
      listenable: focus,
      builder: (_, child) => KFocusRing(
        focused: focus.hasPrimaryFocus,
        radius: KRadius.md,
        child: child!,
      ),
      child: InkWell(
        focusNode: focus,
        borderRadius: KRadius.md,
        onTap: onTap,
        child: child,
      ),
    );
  }
}
